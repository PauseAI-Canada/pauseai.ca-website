defmodule PauseAiCa.Donations.Zeffy do
  @moduledoc "Validated public Zeffy form links. Payment happens entirely on Zeffy."

  def campaign do
    config = Application.get_env(:pauseai_ca, :zeffy_campaign, [])

    with {:ok, url} <- form_url(config[:url]),
         {:ok, embed_url} <- form_url(config[:embed_url]) do
      {:ok, %{url: url, embed_url: embed_url}}
    end
  end

  defp form_url(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{scheme: "https", host: "www.zeffy.com", path: path, userinfo: nil, port: 443}
      when is_binary(path) ->
        if String.contains?(path, "/donation-form/"),
          do: {:ok, url},
          else: {:error, :not_configured}

      _ ->
        {:error, :not_configured}
    end
  end

  defp form_url(_), do: {:error, :not_configured}
end
