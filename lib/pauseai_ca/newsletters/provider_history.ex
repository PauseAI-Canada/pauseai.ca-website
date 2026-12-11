defmodule PauseAiCa.Newsletters.ProviderHistory do
  @moduledoc "Read-only bounded Brevo history requests, shared by polling and explicit results refresh."
  require Logger

  @page_spacing_ms 1_100
  @page_size 500
  @max_pages 4
  @report_page_size 5_000
  def page_size, do: @page_size

  def pages(from, until, offset \\ 0, fetcher \\ &fetch_page/1) do
    pages(from, until, offset, fetcher, @max_pages, [], @page_size)
  end

  @doc "Bounded complete-report reads; background polling keeps its smaller independent budget."
  def report_pages(from, until, fetcher \\ &fetch_page/1) do
    pages(from, until, 0, fetcher, @max_pages, [], @report_page_size)
  end

  defp pages(from, until, offset, fetcher, left, acc, page_size) do
    params = [
      startDate: Date.to_iso8601(from),
      endDate: Date.to_iso8601(until),
      offset: offset,
      limit: page_size,
      sort: "asc"
    ]

    with {:ok, rows} when is_list(rows) and length(rows) <= page_size <- fetcher.(params) do
      all = acc ++ rows

      cond do
        length(rows) < page_size -> {:ok, %{events: all, offset: 0, partial: false}}
        left == 1 -> {:ok, %{events: all, offset: offset + page_size, partial: true}}
        true -> pages(from, until, offset + page_size, fetcher, left - 1, all, page_size)
      end
    else
      {:error, reason} -> {:error, reason}
      _ -> {:error, :invalid_response}
    end
  rescue
    _ -> {:error, :unavailable}
  end

  def fetch_page(params, opts \\ []) do
    if PauseAiCa.MailSafety.environment() in [:production, :test],
      do: fetch_production_page(params, opts),
      else: {:error, :environment_blocked}
  end

  defp fetch_production_page(params, opts) do
    with key when is_binary(key) and key != "" <- Application.get_env(:pauseai_ca, :brevo_api_key) do
      request =
        Req.new(
          base_url: Application.get_env(:pauseai_ca, :brevo_base_url, "https://api.brevo.com/v3"),
          headers: [{"api-key", key}],
          receive_timeout: 8_000,
          connect_options: [timeout: 3_000],
          retry: false
        )
        |> Req.merge(Application.get_env(:pauseai_ca, :brevo_history_req_options, []))

      if Keyword.get(params, :offset, 0) > 0, do: Process.sleep(@page_spacing_ms)

      case request_history(request, params) do
        {:ok, %{status: 200, body: %{"events" => rows}}} when is_list(rows) ->
          {:ok, rows}

        # Brevo returns an empty JSON object for a valid window with no events.
        {:ok, %{status: 200, body: body}} when body == %{} ->
          {:ok, []}

        {:ok, %{status: 200}} ->
          {:error, :invalid_response}

        {:ok, %{status: 429} = response} ->
          if opts[:retry_after] do
            {:error, {:rate_limited, retry_after_seconds(response)}}
          else
            {:error, :rate_limited}
          end

        _ ->
          {:error, :unavailable}
      end
    else
      _ -> {:error, :not_configured}
    end
  rescue
    _ -> {:error, :unavailable}
  end

  defp request_history(request, params) do
    started = System.monotonic_time(:millisecond)
    reference = System.unique_integer([:positive, :monotonic])
    result = Req.get(request, url: "/smtp/statistics/events", params: params)
    elapsed = System.monotonic_time(:millisecond) - started

    case result do
      {:ok, response} ->
        limit = seconds_header(response, "x-sib-ratelimit-limit")
        remaining = seconds_header(response, "x-sib-ratelimit-remaining")
        reset = seconds_header(response, "x-sib-ratelimit-reset")

        Logger.info(
          "Brevo history request=#{reference} elapsed_ms=#{elapsed} status=#{response.status} " <>
            "limit=#{inspect(limit)} remaining=#{inspect(remaining)} reset_seconds=#{inspect(reset)}"
        )

      {:error, _} ->
        Logger.warning("Brevo history request=#{reference} elapsed_ms=#{elapsed} transport_error")
    end

    result
  end

  defp retry_after_seconds(response) do
    retry = seconds_header(response, "retry-after")
    reset = seconds_header(response, "x-sib-ratelimit-reset")
    Enum.max(Enum.reject([retry, reset], &is_nil/1), fn -> nil end)
  end

  defp seconds_header(response, header) do
    with [value | _] <- Req.Response.get_header(response, header),
         {seconds, ""} <- Integer.parse(value),
         true <- seconds in 0..2_147_483_647 do
      seconds
    else
      _ -> nil
    end
  end
end
