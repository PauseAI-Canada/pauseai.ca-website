defmodule PauseAiCaWeb.SlackEventsPlug do
  @moduledoc false
  import Plug.Conn
  alias PauseAiCa.Chat.Slack
  alias PhoenixCommunity.Slack.Signature
  def init(opts), do: opts

  def call(%{method: "POST", request_path: path} = conn, _)
      when path in ["/integrations/slack/events", "/integrations/slack/tasks"] do
    if Slack.configured?() do
      case read_body(conn,
             length: if(path == "/integrations/slack/tasks", do: 8192, else: 1_048_576),
             read_length: 1_048_576,
             read_timeout: 5_000
           ) do
        {:ok, raw, conn} -> receive_signed(conn, raw)
        {:more, _, conn} -> finish(conn, 413, %{"error" => "request_too_large"})
        {:error, _} -> finish(conn, 400, %{"error" => "invalid_body"})
      end
    else
      finish(conn, 503, %{"error" => "not_configured"})
    end
  end

  def call(conn, _), do: conn

  defp receive_signed(conn, raw) do
    with [timestamp] <- get_req_header(conn, "x-slack-request-timestamp"),
         [signature] <- get_req_header(conn, "x-slack-signature"),
         :ok <-
           Signature.verify(
             raw,
             timestamp,
             signature,
             Application.get_env(:pauseai_ca, :slack, %{})[:signing_secret]
           ) do
      dispatch(conn, raw, timestamp, signature)
    else
      _ -> finish(conn, 403, %{"error" => "invalid_signature"})
    end
  end

  defp dispatch(%{request_path: "/integrations/slack/tasks"} = conn, raw, _, _) do
    with ["application/x-www-form-urlencoded" <> _] <- get_req_header(conn, "content-type"),
         {:ok, params} <- decode_command(raw) do
      finish(conn, 200, PauseAiCa.Chat.SlackTasks.reply(params))
    else
      _ -> finish(conn, 400, %{"error" => "invalid_body"})
    end
  end

  defp dispatch(conn, raw, timestamp, signature) do
    with {:ok, body} <- Jason.decode(raw) do
      case body do
        %{"type" => "url_verification", "challenge" => challenge}
        when is_binary(challenge) and byte_size(challenge) <= 256 ->
          finish(conn, 200, %{"challenge" => challenge})

        _ ->
          case Slack.ingest(raw, timestamp, signature) do
            {:ok, _} ->
              finish(conn, 200, %{"accepted" => true})

            {:error, reason} when reason in [:persistence_failed, :intake_failed] ->
              finish(conn, 503, %{"error" => "retry_later"})

            _ ->
              finish(conn, 403, %{"error" => "rejected"})
          end
      end
    else
      _ -> finish(conn, 403, %{"error" => "invalid_signature"})
    end
  end

  defp decode_command(raw) do
    fields = URI.query_decoder(raw) |> Enum.to_list()
    params = Map.new(fields)

    if map_size(params) == length(fields) &&
         Enum.all?(fields, fn {_, v} -> is_binary(v) and String.valid?(v) end),
       do: {:ok, params},
       else: :error
  rescue
    ArgumentError -> :error
  end

  defp finish(conn, status, body),
    do:
      conn
      |> put_resp_content_type("application/json")
      |> send_resp(status, Jason.encode!(body))
      |> halt()
end
