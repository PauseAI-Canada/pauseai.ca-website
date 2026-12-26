if System.get_env("ATDD") == "true" do
  defmodule PauseAiCaWeb.Atdd.StripeGiftTest do
    use AcceptanceHarness.Playwright.Case, async: false
    alias PauseAiCa.Repo
    alias PauseAiCaWeb.AtddEvidence
    @moduletag :atdd

    @scenarios for {locale, language, device} <- [
                     {"en", "English", "Desktop"},
                     {"fr", "French", "Phone"}
                   ],
                   {state, title} <- [
                     {"delayed", "Stripe checkout waits for a delayed script"},
                     {"failed", "Stripe checkout stays off when scripts fail"}
                   ],
                   do: %{
                     id: "DON-STRIPE-01-#{state}-#{locale}",
                     title: "#{title} · #{language}",
                     tags: ["donation", "stripe"],
                     roles: ["Visitor"],
                     language: language,
                     device: device,
                     source_file: __ENV__.file
                   }

    # Holds the page's connection open but silent, so the panel's script has not started yet.
    @hold """
    window.__realSocket = window.WebSocket
    window.WebSocket = function () { return {readyState: 0, send() {}, close() {}} }
    """
    @release """
    window.WebSocket = window.__realSocket
    window.liveSocket.socket.transport = window.__realSocket
    window.liveSocket.disconnect()
    window.liveSocket.connect()
    """

    setup_all do
      AtddEvidence.reset!("DON-STRIPE-01 · checkout matches the choice", @scenarios, %{
        browser: "Chromium",
        viewport: "Desktop and phone"
      })

      on_exit(fn -> AtddEvidence.finalize!() end)
      :ok
    end

    setup do
      Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})
      original = Application.get_env(:pauseai_ca, :stripe_donations)

      Application.put_env(:pauseai_ca, :stripe_donations,
        once: "https://donate.stripe.com/testOnce",
        monthly: [
          {25, "https://donate.stripe.com/testTwentyFive"},
          {100, "https://donate.stripe.com/testHundred"}
        ]
      )

      on_exit(fn -> Application.put_env(:pauseai_ca, :stripe_donations, original || []) end)
    end

    for {locale, path, stripe_locale, once_label, monthly_label, width, height} <- [
          {"en", "/en/donate", "en", "Donate $100", "Donate $25 a month", 1280, 900},
          {"fr", "/fr/faire-un-don", "fr-CA", "Donner 100 $", "Donner 25 $ par mois", 390, 844}
        ] do
      @tag screenshot: true
      @tag browser_context_opts: [viewport: %{width: width, height: height}]
      test "DON-STRIPE-01 delayed script never offers the wrong gift #{locale}", %{conn: conn} do
        {:ok, _} =
          PlaywrightEx.Page.add_init_script(conn.page_id, source: @hold, timeout: 8_000)

        conn
        |> visit(unquote(path))
        |> pick("service", "stripe")
        |> pick("frequency", "once")
        |> pick("amount-once", "100")
        |> assert_checkout_off()
        |> evaluate(@release)
        |> assert_has("[data-phx-main].phx-connected")
        |> assert_has(
          "#donation-stripe-link:not([aria-disabled])[href='https://donate.stripe.com/testOnce?prefilled_amount=10000&locale=#{unquote(stripe_locale)}']",
          text: unquote(once_label)
        )
        |> pick("frequency", "monthly")
        |> assert_has(
          "#donation-stripe-link[href='https://donate.stripe.com/testTwentyFive?locale=#{unquote(stripe_locale)}']",
          text: unquote(monthly_label)
        )
      end

      @tag screenshot: true
      @tag browser_context_opts: [
             viewport: %{width: width, height: height},
             java_script_enabled: false
           ]
      test "DON-STRIPE-01 failed script leaves checkout off #{locale}", %{conn: conn} do
        conn
        |> visit(unquote(path))
        |> pick("service", "stripe")
        |> pick("frequency", "once")
        |> pick("amount-once", "100")
        |> assert_checkout_off()
        |> assert_has("[data-gift-wait]")
        |> pick("service", "zeffy")
        |> assert_has("#donation-zeffy-link[href*='zeffy.com']")
      end
    end

    # The radios sit under their labels, so choose them the way a visitor does.
    defp pick(conn, group, value),
      do: click(conn, "label:has([name='donation-#{group}'][value='#{value}'])")

    defp assert_checkout_off(conn) do
      conn
      |> assert_has("#donation-stripe-link[aria-disabled=true]")
      |> refute_has("#donation-stripe-link[href]")
    end
  end
end
