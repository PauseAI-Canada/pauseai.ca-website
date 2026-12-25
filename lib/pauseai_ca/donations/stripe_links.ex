defmodule PauseAiCa.Donations.StripeLinks do
  @moduledoc "Live card donation links configured by the national Stripe account administrator."

  # These retired links belonged to the previous merchant. An old release
  # configuration must never send a national gift back to that checkout.
  @retired_codes ~w(
    9B6cN76ZP4r651m5ot4Rq00
    14AfZjfwl6ze1Pa6sx4Rq01
    bJe4gB3ND4r69hCaIN4Rq02
    9B6bJ3gApg9ObpK6sx4Rq03
    dRmfZj3ND6ze1Pa8AF4Rq04
    00weVf83T2iY3Xi3gl4Rq05
    14A8wR6ZPe1GctO2ch4Rq06
  )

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
    case Regex.run(~r{\Ahttps://(?:donate|buy)\.stripe\.com/([A-Za-z0-9]+)\z}, url,
           capture: :all_but_first
         ) do
      [code] when code not in @retired_codes -> url
      _ -> nil
    end
  end

  defp payment_link(_), do: nil
end
