defmodule PauseAiCaWeb.TeamPageTest do
  use PauseAiCaWeb.ConnCase, async: true

  test "both editions list the core team and the board, with a portrait for each", %{conn: conn} do
    for {path, board} <- [
          {~p"/en/team", "Board of Directors"},
          {~p"/fr/equipe", "Conseil d’administration"}
        ] do
      html = conn |> get(path) |> html_response(200)
      doc = LazyHTML.from_document(html)
      assert doc |> LazyHTML.query("#core-team li") |> Enum.count() == 9
      assert doc |> LazyHTML.query("#board li") |> Enum.count() == 5
      assert html =~ board
      refute html =~ "Hathaway"

      people = doc |> LazyHTML.query("#core-team, #board") |> LazyHTML.text()

      for label <- ["Paid full-time", "Volunteer", "Rémunéré", "Bénévole"],
          do: refute(people =~ label)

      assert doc |> LazyHTML.query("#board-muhammad-zane") |> LazyHTML.text() =~
               ~r/Board Director|Administrateur/

      for person <- PauseAiCa.Team.everyone("en") do
        assert html =~ person.name
        assert File.exists?("priv/static/images/team/#{person.id}.webp")
      end
    end
  end

  test "About states one theory of change, links the outlook and introduces the team", %{
    conn: conn
  } do
    html = conn |> get(~p"/en/about") |> html_response(200)
    doc = LazyHTML.from_document(html)

    assert doc |> LazyHTML.query("#about-outlook") |> LazyHTML.attribute("href") == [
             "/documents/paic-outlook-2027.pdf"
           ]

    assert doc |> LazyHTML.query("#about-team li") |> Enum.count() == 9
    board = LazyHTML.query(doc, "#about-board li")
    assert Enum.count(board) == 5
    assert LazyHTML.text(board) =~ "Glen Webster"
    assert LazyHTML.text(board) =~ "National Leader and Board Director"
    assert doc |> LazyHTML.query("#about-team-link[href='/en/team']") |> Enum.count() == 1
  end

  test "photo credits live in one dialog that every page can open", %{conn: conn} do
    for path <- [~p"/en", ~p"/fr", ~p"/en/our-actions", ~p"/en/learn"] do
      doc = conn |> get(path) |> html_response(200) |> LazyHTML.from_document()
      dialog = LazyHTML.query(doc, "#photo-credits[popover]")
      assert Enum.count(dialog) == 1
      assert LazyHTML.text(dialog) =~ "Clara Lacasse"
      assert LazyHTML.text(dialog) =~ "David Akio Grant"
      refute doc |> LazyHTML.query("[popovertarget='photo-credits']") |> Enum.empty?()
    end
  end

  test "the four About pages share one set of tabs in both editions", %{conn: conn} do
    for paths <- [
          ~w(/en/about /en/outlook-2027 /en/our-actions /en/team),
          ~w(/fr/a-propos /fr/perspectives-2027 /fr/nos-actions /fr/equipe)
        ],
        path <- paths do
      doc = conn |> get(path) |> html_response(200) |> LazyHTML.from_document()
      tabs = LazyHTML.query(doc, "#about-tabs a")
      assert LazyHTML.attribute(tabs, "href") == paths

      assert doc
             |> LazyHTML.query("#about-tabs [aria-current=page]")
             |> LazyHTML.attribute("href") ==
               [path]
    end
  end

  test "Events shows the national calendar in both editions", %{conn: conn} do
    for path <- [~p"/en/events", ~p"/fr/evenements"] do
      doc = conn |> get(path) |> html_response(200) |> LazyHTML.from_document()
      [src] = doc |> LazyHTML.query("#events-calendar") |> LazyHTML.attribute("src")
      assert src =~ "https://luma.com/embed/calendar/cal-tsYv79s4aTQC16Q/events"
    end
  end

  test "the press contact is the shared media address, not a volunteer's", %{conn: conn} do
    for path <- [
          ~p"/en/montreal-protest-2026-11-14/press-release",
          ~p"/fr/manifestation-montreal-2026-11-14/communique"
        ] do
      html = conn |> get(path) |> html_response(200)
      assert html =~ ~s(href="mailto:media@pauseai.ca")
      refute html =~ "Manolis"
      refute html =~ "514 214"
      assert html =~ "drive.google.com/drive/folders/"
    end
  end

  test "the outlook page describes advocacy by its activities", %{conn: conn} do
    html = conn |> get(~p"/en/outlook-2027") |> html_response(200)
    assert html =~ "into advocacy: letters to MPs"
    refute html =~ "political advocacy"
    refute html =~ "25 pages"
    assert html =~ "Go to a section"
    refute conn |> get(~p"/en/about") |> html_response(200) =~ "25 pages"
  end

  test "the donation questions make no promise of a receipt or a deduction", %{conn: conn} do
    for path <- [~p"/en/donate", ~p"/fr/faire-un-don"] do
      doc = conn |> get(path) |> html_response(200) |> LazyHTML.from_document()
      assert doc |> LazyHTML.query("#donation-faq details") |> Enum.count() == 4

      assert doc |> LazyHTML.query("#donation-faq a") |> LazyHTML.attribute("href") |> Enum.uniq() ==
               ["mailto:donate@pauseai.ca"]
    end

    text =
      conn
      |> get(~p"/en/donate")
      |> html_response(200)
      |> LazyHTML.from_document()
      |> LazyHTML.query("#donation-faq")
      |> LazyHTML.text()

    assert text =~ "not a registered charity"

    assert text =~
             "If you would like to give securities or make another non-cash gift, please write to us."

    assert text =~ "Gifts made directly to us do not come with an official donation receipt."
  end

  test "Learn holds the warning shot after the risks and ends with the game", %{conn: conn} do
    doc = conn |> get(~p"/en") |> html_response(200) |> LazyHTML.from_document()

    ids = doc |> LazyHTML.query("#learn-menu .pa-panel a") |> LazyHTML.attribute("id")
    assert Enum.take(ids, -4) == ~w(learn-risks learn-warning-shot learn-basket learn-rogue-game)
    assert doc |> LazyHTML.query("#learn-rogue-game") |> LazyHTML.text() == "Rogue Agent Game"
  end
end
