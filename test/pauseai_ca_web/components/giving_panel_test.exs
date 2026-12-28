defmodule PauseAiCaWeb.GivingPanelTest do
  use PauseAiCaWeb.ConnCase, async: false
  import Phoenix.LiveViewTest

  defp stripe(settings) do
    original = Application.get_env(:pauseai_ca, :stripe_donations)
    on_exit(fn -> Application.put_env(:pauseai_ca, :stripe_donations, original || []) end)
    Application.put_env(:pauseai_ca, :stripe_donations, settings)
  end

  test "without PauseAI Canada's own links, Stripe is not offered", %{conn: conn} do
    # A retired link from the previous merchant and a non-Stripe address both count as unset.
    stripe(
      once: "https://donate.stripe.com/9B6cN76ZP4r651m5ot4Rq00",
      monthly: [{25, "https://example.org/pay"}, {50, nil}]
    )

    {:ok, view, html} = live(conn, ~p"/en/donate")
    assert has_element?(view, "#donation-zeffy-link")
    refute has_element?(view, "#donation-stripe")
    refute has_element?(view, "[name='donation-service']")
    refute html =~ "stripe.com"
  end

  test "configured links carry the chosen amount and the page language", %{conn: conn} do
    stripe(
      once: "https://donate.stripe.com/testOnce",
      monthly: [
        {10, "https://donate.stripe.com/testTen"},
        {25, "https://donate.stripe.com/testTwentyFive"}
      ]
    )

    for {path, locale, label} <- [
          {~p"/en/donate", "en", "Donate with Stripe"},
          {~p"/fr/faire-un-don", "fr-CA", "Donner avec Stripe"}
        ] do
      {:ok, view, _} = live(conn, path)
      assert has_element?(view, "[name='donation-service'][value=zeffy][checked]")

      # The page never arrives with a payable link: the script adds it once it matches the choice.
      assert has_element?(view, "#donation-stripe-link[aria-disabled=true]:not([href])", label)

      for {name, amount, href} <- [
            {"monthly", 25, "testTwentyFive?locale=#{locale}"},
            {"once", 100, "testOnce?prefilled_amount=10000&locale=#{locale}"}
          ] do
        assert has_element?(
                 view,
                 "[name='donation-amount-#{name}'][value='#{amount}'][data-href='https://donate.stripe.com/#{href}']"
               )
      end
    end
  end

  test "a gift link redirects to its checkout and an unknown choice stays on the page", %{
    conn: conn
  } do
    stripe(once: nil, monthly: [{25, "https://donate.stripe.com/testTwentyFive"}])

    assert redirected_to(get(conn, "/en/donate?gift=monthly-25")) ==
             "https://donate.stripe.com/testTwentyFive"

    assert html_response(get(conn, "/en/donate?gift=monthly-7"), 200)
    assert html_response(get(conn, "/en/donate?gift=once"), 200)
  end

  test "Zeffy's form sits on the page only when that setting is on", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/en/donate")
    refute has_element?(view, "#donation-zeffy iframe")

    Application.put_env(:pauseai_ca, :zeffy_form_on_page, true)
    on_exit(fn -> Application.delete_env(:pauseai_ca, :zeffy_form_on_page) end)
    {:ok, view, _} = live(conn, ~p"/en/donate")
    assert has_element?(view, "#donation-zeffy iframe[src*='zeffy.com/embed/']")
    assert has_element?(view, "#donation-zeffy-link", "Open the form on Zeffy")
  end
end
