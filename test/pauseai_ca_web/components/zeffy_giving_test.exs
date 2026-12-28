defmodule PauseAiCaWeb.ZeffyGivingTest do
  use PauseAiCaWeb.ConnCase, async: false
  import Phoenix.LiveViewTest

  @url "https://www.zeffy.com/en-CA/donation-form/donate-to-change-lives-32430"

  test "both editions lead with the public Zeffy form and load no third party by default", %{
    conn: conn
  } do
    for {path, label} <- [
          {~p"/en/donate", "Donate with Zeffy"},
          {~p"/fr/faire-un-don", "Donner avec Zeffy"}
        ] do
      {:ok, view, html} = live(conn, path)
      assert has_element?(view, "#donation-zeffy-link[href='#{@url}'][target='_blank']", label)
      refute has_element?(view, "iframe")
      refute html =~ "stripe.com"
    end
  end

  test "the page states not-for-profit status without promising a tax receipt", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/en/donate")
    assert has_element?(view, "#donation-give", "federally incorporated not-for-profit")

    assert has_element?(
             view,
             "#donation-give",
             "do not assume that your donation is tax-deductible"
           )

    # The words may appear only in the question about it and in the answer "not a registered charity".
    refute html
           |> String.replace("Is PauseAI Canada a registered charity?", "")
           |> String.replace("not a registered charity", "") =~ ~r/registered charity/i
  end

  test "a missing or foreign link never renders a payment destination", %{conn: conn} do
    original = Application.get_env(:pauseai_ca, :zeffy_campaign)
    on_exit(fn -> Application.put_env(:pauseai_ca, :zeffy_campaign, original) end)

    for config <- [[], [url: "https://example.org/donation-form/x", embed_url: @url]] do
      Application.put_env(:pauseai_ca, :zeffy_campaign, config)
      {:ok, view, _} = live(conn, ~p"/en/donate")
      assert has_element?(view, "#donation-zeffy-unavailable[role=status]")
      refute has_element?(view, "#donation-zeffy-link")
    end
  end
end
