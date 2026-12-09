defmodule PauseAiCa.Donations.StripeLinks do
  @moduledoc "Live card donation links configured by the national Stripe account administrator."

  def options do
    settings = Application.get_env(:pauseai_ca, :stripe_donations, [])

    monthly =
      for {amount, url} <- Keyword.get(settings, :monthly, []),
          href = payment_link(url),
          do: {amount, href}

    %{once: payment_link(settings[:once]), monthly: monthly}
  end

  def checkout("once"), do: options().once

  def checkout("monthly-" <> amount) do
    Enum.find_value(options().monthly, fn {cad, href} ->
      if Integer.to_string(cad) == amount, do: href
    end)
  end

  def checkout(_), do: nil

  defp payment_link(url) when is_binary(url) do
    if Regex.match?(~r{\Ahttps://(?:donate|buy)\.stripe\.com/[A-Za-z0-9]+\z}, url), do: url
  end

  defp payment_link(_), do: nil
end
