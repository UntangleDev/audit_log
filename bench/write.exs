# Keeps benchmark connection settings separate from application repository
# configuration.
defmodule AuditLog.Benchmark.Repo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :audit_log,
    adapter: Ecto.Adapters.Postgres
end

# Measures supported audit writes against isolated PostgreSQL tables and saves
# enough context for a later run to interpret the result.
defmodule AuditLog.Benchmark do
  @moduledoc false

  alias AuditLog.{Actor, Context, Event, Migration, Subject}
  alias AuditLog.Benchmark.Repo
  alias Benchee.{Scenario, Suite}
  alias Ecto.Adapters.SQL

  @database_url "postgresql://postgres:postgres@localhost:5432/audit_log_benchmark"
  @database_name "audit_log_benchmark"
  @result_format_version 1
  @scenario_ids [:ecto_baseline, :minimal_event, :metadata_event]

  @spec run() :: :ok
  def run do
    mode = mode!()
    url = start_repo!()
    database_name = assert_database!()
    database = database_info(database_name, url)
    system = Benchee.system(%Suite{}).system
    configuration = benchmark_configuration(mode)
    conditions = benchmark_conditions!(mode, system, configuration)
    environment = environment(system, database, storage!(mode))
    result_path = result_path(mode)
    previous_result = load_previous_result!(result_path)

    assert_compatible_reference!(previous_result, environment, configuration)
    print_header(mode, database, configuration, conditions)

    inputs = benchmark_inputs()
    runs = run_rounds(configuration, inputs)
    conditions = Map.put(conditions, "load_average_1m_at_end", one_minute_load_average!())
    result = build_result(runs, environment, configuration, conditions)

    print_summary(result)
    print_previous_comparison(previous_result, result)
    write_result!(result_path, result)

    :ok
  end

  defp mode! do
    case System.get_env("AUDIT_LOG_BENCH_MODE", "reference") do
      "reference" -> :reference
      "smoke" -> :smoke
      _mode -> raise ArgumentError, "AUDIT_LOG_BENCH_MODE must be reference or smoke"
    end
  end

  defp benchmark_configuration(:reference) do
    %{
      mode: :reference,
      warmup_seconds: 5,
      measurement_seconds: 20,
      memory_measurement_seconds: 0,
      reduction_measurement_seconds: 0,
      parallel: 1,
      pre_check: true,
      exclude_outliers: false,
      maximum_load_average_per_core: 0.5,
      maximum_median_spread_percent: 20.0,
      percentiles: [50, 99],
      scenario_orders: rotations(@scenario_ids)
    }
  end

  defp benchmark_configuration(:smoke) do
    %{
      mode: :smoke,
      warmup_seconds: 1,
      measurement_seconds: 1,
      memory_measurement_seconds: 0,
      reduction_measurement_seconds: 0,
      parallel: 1,
      pre_check: true,
      exclude_outliers: false,
      maximum_load_average_per_core: 0.5,
      maximum_median_spread_percent: 20.0,
      percentiles: [50, 99],
      scenario_orders: [@scenario_ids]
    }
  end

  defp rotations(scenarios) do
    scenarios
    |> Enum.with_index()
    |> Enum.map(fn {_scenario, offset} ->
      Enum.drop(scenarios, offset) ++ Enum.take(scenarios, offset)
    end)
  end

  defp storage!(:smoke), do: System.get_env("AUDIT_LOG_BENCH_STORAGE", "not recorded")

  defp storage!(:reference) do
    case System.get_env("AUDIT_LOG_BENCH_STORAGE") do
      nil ->
        raise ArgumentError,
              "AUDIT_LOG_BENCH_STORAGE must describe the benchmark database storage"

      value ->
        value = String.trim(value)

        if value == "" or String.length(value) > 200 do
          raise ArgumentError,
                "AUDIT_LOG_BENCH_STORAGE must contain 1 to 200 characters"
        end

        value
    end
  end

  defp result_path(:smoke), do: nil

  defp result_path(:reference) do
    name = System.get_env("AUDIT_LOG_BENCH_RESULT", "reference")

    if Regex.match?(~r/\A[a-z0-9][a-z0-9_-]*\z/, name) do
      Path.join([__DIR__, "results", "#{name}.json"])
    else
      raise ArgumentError,
            "AUDIT_LOG_BENCH_RESULT must contain lowercase ASCII letters, digits, hyphens, or underscores"
    end
  end

  defp start_repo! do
    url = System.get_env("AUDIT_LOG_BENCH_DATABASE_URL", @database_url)

    {:ok, _pid} =
      Repo.start_link(
        url: url,
        pool_size: 1,
        log: false,
        show_sensitive_data_on_connection_error: false
      )

    url
  end

  defp assert_database! do
    expected_name = System.get_env("AUDIT_LOG_BENCH_DATABASE_NAME", @database_name)
    %{rows: [[actual_name]]} = SQL.query!(Repo, "SELECT current_database()")

    if expected_name == "" or actual_name != expected_name do
      raise RuntimeError,
            "benchmark database identity check failed; set " <>
              "AUDIT_LOG_BENCH_DATABASE_NAME to the exact disposable database " <>
              "name before rerunning the benchmark"
    end

    actual_name
  end

  defp database_info(name, url) do
    uri = URI.parse(url)

    %{
      "name" => name,
      "endpoint" => %{
        "scheme" => uri.scheme,
        "host" => uri.host,
        "port" => uri.port
      },
      "server_version" => setting!("server_version"),
      "fsync" => setting!("fsync"),
      "synchronous_commit" => setting!("synchronous_commit"),
      "full_page_writes" => setting!("full_page_writes"),
      "shared_buffers" => setting!("shared_buffers")
    }
  end

  defp setting!(name) do
    %{rows: [[value]]} = SQL.query!(Repo, "SHOW #{name}")
    value
  end

  defp environment(system, database, storage) do
    %{
      "operating_system" => to_string(system.os),
      "cpu" => system.cpu_speed,
      "available_cores" => system.num_cores,
      "available_memory" => system.available_memory,
      "elixir" => system.elixir,
      "erlang" => system.erlang,
      "jit_enabled" => system.jit_enabled?,
      "benchee" => Application.spec(:benchee, :vsn) |> to_string(),
      "repository_connections" => 1,
      "storage" => storage,
      "postgresql" => database
    }
  end

  defp benchmark_conditions!(mode, system, configuration) do
    load_average = one_minute_load_average!()
    load_per_core = load_average / system.num_cores

    if mode == :reference and load_per_core > configuration.maximum_load_average_per_core do
      raise RuntimeError,
            "benchmark host is busy; one-minute load per core is " <>
              "#{decimal(load_per_core)}, above the configured limit of " <>
              "#{decimal(configuration.maximum_load_average_per_core)}; " <>
              "wait for competing work to finish or use smoke mode"
    end

    %{
      "load_average_1m_at_start" => load_average,
      "load_average_per_core_at_start" => load_per_core
    }
  end

  defp one_minute_load_average! do
    with {output, 0} <-
           System.cmd("uptime", [], env: [{"LC_ALL", "C"}], stderr_to_stdout: true),
         [_, average] <- Regex.run(~r/load averages?:\s*([0-9]+(?:\.[0-9]+)?)/, output),
         {average, ""} <- Float.parse(average) do
      average
    else
      _error ->
        raise RuntimeError,
              "could not measure host load with uptime; install uptime or use smoke mode"
    end
  end

  defp benchmark_inputs do
    actor = Actor.new!("service", "benchmark", label: "Benchmark")
    context = Context.new!(actor)
    subject = Subject.new!("benchmark_record", "1")

    baseline_attrs = %{
      action: "benchmark.recorded",
      actor_type: actor.type,
      actor_id: actor.id,
      actor_label: actor.label,
      subject_type: subject.type,
      subject_id: subject.id,
      correlation_id: context.correlation_id,
      metadata: %{}
    }

    {context, subject, baseline_attrs}
  end

  defp run_rounds(configuration, inputs) do
    configuration.scenario_orders
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {order, round} ->
      order
      |> Enum.with_index(1)
      |> Enum.map(fn {scenario_id, position} ->
        run_scenario(scenario_id, round, position, configuration, inputs)
      end)
    end)
  end

  defp run_scenario(scenario_id, round, position, configuration, inputs) do
    prefix = benchmark_prefix(scenario_id, round, position)
    {title, job} = scenario(scenario_id, prefix, inputs)
    total_rounds = length(configuration.scenario_orders)

    IO.puts(
      "Round #{round}/#{total_rounds}, position #{position}/#{length(@scenario_ids)}: #{title}"
    )

    try do
      install_schema!(prefix)

      suite =
        Benchee.run(
          %{title => job},
          warmup: configuration.warmup_seconds,
          time: configuration.measurement_seconds,
          memory_time: configuration.memory_measurement_seconds,
          reduction_time: configuration.reduction_measurement_seconds,
          parallel: configuration.parallel,
          exclude_outliers: configuration.exclude_outliers,
          percentiles: configuration.percentiles,
          pre_check: configuration.pre_check,
          formatters: [],
          print: [benchmarking: false, configuration: false, fast_warning: false]
        )

      scenario_result(scenario_id, round, position, suite)
    after
      drop_schema!(prefix)
    end
  end

  defp scenario(:ecto_baseline, prefix, {_context, _subject, baseline_attrs}) do
    {"Ecto insert baseline",
     fn ->
       baseline_attrs
       |> Map.put(:id, Ecto.UUID.generate())
       |> then(&Event.changeset(%Event{}, &1))
       |> Repo.insert!(prefix: prefix)
     end}
  end

  defp scenario(:minimal_event, prefix, {context, subject, _baseline_attrs}) do
    {"AuditLog.record!/5, minimal event",
     fn ->
       AuditLog.record!(Repo, "benchmark.recorded", context, subject, prefix: prefix)
     end}
  end

  defp scenario(:metadata_event, prefix, {context, subject, _baseline_attrs}) do
    {"AuditLog.record!/5, metadata event",
     fn ->
       AuditLog.record!(
         Repo,
         "benchmark.recorded",
         context,
         subject,
         prefix: prefix,
         reason: "Measured benchmark event",
         metadata: %{
           request: %{method: "POST", path: "/benchmark"},
           fields: ["status", "owner"]
         }
       )
     end}
  end

  defp scenario_result(scenario_id, round, position, %Suite{
         scenarios: [
           %Scenario{run_time_data: %{statistics: statistics}}
         ]
       }) do
    %{
      id: scenario_id,
      round: round,
      position: position,
      average_ns: statistics.average,
      median_ns: statistics.median,
      p99_ns: Map.fetch!(statistics.percentiles, 99),
      deviation_percent: statistics.std_dev_ratio * 100,
      sample_size: statistics.sample_size
    }
  end

  defp benchmark_prefix(scenario_id, round, position) do
    suffix = System.unique_integer([:positive])
    "audit_log_bench_#{scenario_slug(scenario_id)}_#{round}_#{position}_#{suffix}"
  end

  defp scenario_slug(:ecto_baseline), do: "baseline"
  defp scenario_slug(:minimal_event), do: "minimal"
  defp scenario_slug(:metadata_event), do: "metadata"

  defp install_schema!(prefix) do
    SQL.query!(Repo, ~s(CREATE SCHEMA "#{prefix}"))

    for statement <- Migration.__statements__(:up, prefix: prefix) do
      SQL.query!(Repo, statement)
    end
  end

  defp drop_schema!(prefix) do
    SQL.query!(Repo, ~s(DROP SCHEMA IF EXISTS "#{prefix}" CASCADE))
  end

  defp build_result(runs, environment, configuration, conditions) do
    scenario_results =
      Map.new(@scenario_ids, fn scenario_id ->
        scenario_runs = Enum.filter(runs, &(&1.id == scenario_id))
        {to_string(scenario_id), scenario_result(scenario_id, scenario_runs)}
      end)

    median_orders = median_orders(runs)

    order_consistent? =
      length(median_orders) > 1 and length(Enum.uniq(median_orders)) == 1

    spread_within_limit? =
      Enum.all?(scenario_results, fn {_id, scenario} ->
        scenario["summary"]["median_spread_percent"] <=
          configuration.maximum_median_spread_percent
      end)

    relative_comparison? = order_consistent? and spread_within_limit?
    scenario_results = maybe_add_ratios(scenario_results, relative_comparison?)

    %{
      "format_version" => @result_format_version,
      "benchmark" => "audit_log_write",
      "recorded_at" => DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
      "source" => source_info(),
      "environment" => environment,
      "conditions" => conditions,
      "configuration" => json_configuration(configuration),
      "comparison" => %{
        "median_order_consistent" => order_consistent?,
        "median_spread_within_limit" => spread_within_limit?,
        "relative_median_comparison_available" => relative_comparison?,
        "median_orders" => Enum.map(median_orders, &Enum.map(&1, fn id -> to_string(id) end))
      },
      "scenarios" => scenario_results
    }
  end

  defp scenario_result(scenario_id, runs) do
    medians = Enum.map(runs, & &1.median_ns)
    p99s = Enum.map(runs, & &1.p99_ns)
    median_min = Enum.min(medians)
    median_max = Enum.max(medians)

    %{
      "title" => scenario_title(scenario_id),
      "supported_application_path" => scenario_id != :ecto_baseline,
      "runs" => Enum.map(runs, &json_run/1),
      "summary" => %{
        "median_of_medians_ns" => median(medians),
        "median_range_ns" => [median_min, median_max],
        "median_spread_percent" => percentage_spread(median_min, median_max),
        "median_of_p99s_ns" => median(p99s),
        "p99_range_ns" => [Enum.min(p99s), Enum.max(p99s)]
      }
    }
  end

  defp scenario_title(:ecto_baseline), do: "Ecto insert baseline"
  defp scenario_title(:minimal_event), do: "AuditLog.record!/5, minimal event"
  defp scenario_title(:metadata_event), do: "AuditLog.record!/5, metadata event"

  defp json_run(run) do
    %{
      "round" => run.round,
      "position" => run.position,
      "average_ns" => run.average_ns,
      "median_ns" => run.median_ns,
      "p99_ns" => run.p99_ns,
      "deviation_percent" => run.deviation_percent,
      "sample_size" => run.sample_size
    }
  end

  defp median_orders(runs) do
    runs
    |> Enum.group_by(& &1.round)
    |> Enum.sort_by(fn {round, _runs} -> round end)
    |> Enum.map(fn {_round, round_runs} ->
      round_runs
      |> Enum.sort_by(& &1.median_ns)
      |> Enum.map(& &1.id)
    end)
  end

  defp maybe_add_ratios(results, false), do: results

  defp maybe_add_ratios(results, true) do
    baseline = get_in(results, ["ecto_baseline", "summary", "median_of_medians_ns"])

    Map.new(results, fn {id, result} ->
      scenario_median = get_in(result, ["summary", "median_of_medians_ns"])
      result = put_in(result, ["summary", "median_ratio_to_baseline"], scenario_median / baseline)
      {id, result}
    end)
  end

  defp median(values) do
    sorted = Enum.sort(values)
    middle = div(length(sorted), 2)

    if rem(length(sorted), 2) == 1 do
      Enum.at(sorted, middle)
    else
      (Enum.at(sorted, middle - 1) + Enum.at(sorted, middle)) / 2
    end
  end

  defp percentage_spread(minimum, maximum), do: (maximum / minimum - 1) * 100

  defp json_configuration(configuration) do
    %{
      "mode" => to_string(configuration.mode),
      "warmup_seconds" => configuration.warmup_seconds,
      "measurement_seconds" => configuration.measurement_seconds,
      "memory_measurement_seconds" => configuration.memory_measurement_seconds,
      "reduction_measurement_seconds" => configuration.reduction_measurement_seconds,
      "parallel" => configuration.parallel,
      "pre_check" => configuration.pre_check,
      "exclude_outliers" => configuration.exclude_outliers,
      "maximum_load_average_per_core" => configuration.maximum_load_average_per_core,
      "maximum_median_spread_percent" => configuration.maximum_median_spread_percent,
      "percentiles" => configuration.percentiles,
      "scenario_orders" =>
        Enum.map(configuration.scenario_orders, fn order ->
          Enum.map(order, &to_string/1)
        end)
    }
  end

  defp source_info do
    %{
      "audit_log_version" => Mix.Project.config()[:version],
      "git_revision" => git_revision(),
      "git_dirty" => git_dirty?(),
      "source_sha256" => source_sha256()
    }
  end

  defp git_revision do
    case System.cmd("git", ["rev-parse", "HEAD"], cd: project_root(), stderr_to_stdout: true) do
      {revision, 0} -> String.trim(revision)
      {_output, _status} -> nil
    end
  end

  defp git_dirty? do
    case System.cmd("git", ["status", "--porcelain"],
           cd: project_root(),
           stderr_to_stdout: true
         ) do
      {"", 0} -> false
      {_output, 0} -> true
      {_output, _status} -> nil
    end
  end

  defp source_sha256 do
    digest =
      source_paths()
      |> Enum.reduce(:crypto.hash_init(:sha256), fn path, hash ->
        relative_path = Path.relative_to(path, project_root())
        :crypto.hash_update(hash, [relative_path, 0, File.read!(path), 0])
      end)
      |> :crypto.hash_final()

    Base.encode16(digest, case: :lower)
  end

  defp source_paths do
    patterns = ["lib/**/*.ex", "priv/sql/*.sql", "mix.exs", "mix.lock", "bench/write.exs"]

    patterns
    |> Enum.flat_map(&Path.wildcard(Path.join(project_root(), &1)))
    |> Enum.sort()
  end

  defp project_root, do: Path.expand("..", __DIR__)

  defp load_previous_result!(nil), do: nil

  defp load_previous_result!(path) do
    if File.exists?(path) do
      with {:ok, contents} <- File.read(path),
           {:ok, result} when is_map(result) <- Jason.decode(contents) do
        result
      else
        _error ->
          raise RuntimeError,
                "could not read the existing benchmark reference; repair or remove " <>
                  "#{Path.relative_to_cwd(path)}, or select another AUDIT_LOG_BENCH_RESULT"
      end
    end
  end

  defp assert_compatible_reference!(nil, _environment, _configuration), do: :ok

  defp assert_compatible_reference!(previous, environment, configuration) do
    compatible? =
      previous["format_version"] == @result_format_version and
        previous["environment"] == environment and
        previous["configuration"] == json_configuration(configuration)

    if compatible? do
      :ok
    else
      raise RuntimeError,
            "existing benchmark reference uses a different environment or configuration; " <>
              "set AUDIT_LOG_BENCH_RESULT to a new result name"
    end
  end

  defp print_header(mode, database, configuration, conditions) do
    total_runs =
      Enum.reduce(configuration.scenario_orders, 0, fn order, count ->
        count + length(order)
      end)

    IO.puts("PostgreSQL #{database["server_version"]}")
    IO.puts("Benchmark mode: #{mode}")
    IO.puts("Scenario runs: #{total_runs}")
    IO.puts("Warmup per run: #{configuration.warmup_seconds} s")
    IO.puts("Measurement per run: #{configuration.measurement_seconds} s")
    IO.puts("One-minute load per core: #{decimal(conditions["load_average_per_core_at_start"])}")
  end

  defp print_summary(result) do
    IO.puts("\nAbsolute latency summary")
    IO.puts("Scenario | median of medians | median range | median of p99s")

    Enum.each(@scenario_ids, fn scenario_id ->
      scenario = get_in(result, ["scenarios", to_string(scenario_id)])
      summary = scenario["summary"]
      [range_min, range_max] = summary["median_range_ns"]

      IO.puts(
        "#{scenario["title"]} | #{milliseconds(summary["median_of_medians_ns"])} | " <>
          "#{milliseconds(range_min)}-#{milliseconds(range_max)} | " <>
          milliseconds(summary["median_of_p99s_ns"])
      )
    end)

    if result["comparison"]["relative_median_comparison_available"] do
      IO.puts("The run established a repeatable median ordering and reports relative ratios.")
    else
      IO.puts("The run did not establish a repeatable relative median difference.")
    end
  end

  defp print_previous_comparison(nil, _result), do: :ok

  defp print_previous_comparison(previous, result) do
    comparable? =
      get_in(previous, ["comparison", "relative_median_comparison_available"]) and
        get_in(result, ["comparison", "relative_median_comparison_available"])

    if comparable? do
      IO.puts("\nMedian change from the previous compatible reference")
      IO.puts("Scenario | median")

      Enum.each(@scenario_ids, fn scenario_id ->
        id = to_string(scenario_id)
        previous_summary = get_in(previous, ["scenarios", id, "summary"])
        current_summary = get_in(result, ["scenarios", id, "summary"])

        IO.puts(
          "#{scenario_title(scenario_id)} | " <>
            percentage_change(
              previous_summary["median_of_medians_ns"],
              current_summary["median_of_medians_ns"]
            )
        )
      end)
    else
      IO.puts("No relative change is reported because a reference failed the stability gate.")
    end
  end

  defp percentage_change(previous, current) do
    change = (current / previous - 1) * 100
    :erlang.float_to_binary(change, decimals: 1) <> "%"
  end

  defp decimal(value), do: :erlang.float_to_binary(value, decimals: 2)

  defp milliseconds(nanoseconds) do
    :erlang.float_to_binary(nanoseconds / 1_000_000, decimals: 3) <> " ms"
  end

  defp write_result!(nil, _result), do: :ok

  defp write_result!(path, result) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, Jason.encode!(result, pretty: true) <> "\n")
    IO.puts("Reference written to #{Path.relative_to_cwd(path)}")
  end
end

AuditLog.Benchmark.run()
