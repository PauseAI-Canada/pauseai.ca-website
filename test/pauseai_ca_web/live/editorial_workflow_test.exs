defmodule PauseAiCaWeb.EditorialWorkflowTest do
  use PauseAiCaWeb.ConnCase, async: false

  import Ecto.Query
  import PauseAiCa.AccountsFixtures
  import Phoenix.LiveViewTest

  alias PauseAiCa.Accounts.User
  alias PauseAiCa.Editorial.Edit
  alias PauseAiCa.Repo

  test "two administrators use the editor and publication leaves other editions alone", %{
    conn: conn
  } do
    editor = user_fixture() |> Ecto.Changeset.change(superadmin: true) |> Repo.update!()
    other = user_fixture() |> Ecto.Changeset.change(superadmin: true) |> Repo.update!()

    management = log_in_user(build_conn(), editor)
    other_management = log_in_user(build_conn(), other)
    assert {:ok, _, manage} = live(management, "/manage")
    assert manage =~ "/manage/editorial"
    assert {:ok, _, list} = live(management, "/manage/editorial")
    assert list =~ "/manage/editorial/strategy/fr"
    assert {:ok, view, original} = live(management, "/manage/editorial/about/en")
    assert original =~ "Who we are"
    assert {:ok, stale, _} = live(other_management, "/manage/editorial/about/en")

    form = "#national-page-form"
    preview_path = "/manage/editorial/about/en/preview"

    assert view |> form(form, %{"content" => %{"title" => "Fixture About"}}) |> render_submit() =~
             "Draft saved"

    assert html_response(get(conn, "/en/about"), 200) =~ "Who we are"

    preview = get(management, preview_path)
    assert html_response(preview, 200) =~ "Fixture About"
    assert html_response(preview, 200) =~ "noindex"
    assert get_resp_header(preview, "cache-control") == ["private, no-store"]

    assert stale |> form(form, %{"content" => %{"title" => "Other edits"}}) |> render_submit() =~
             "Someone saved a newer draft"

    assert render(stale) =~ "Other edits"
    assert render_click(view, "publish") =~ "Published"
    assert html_response(get(conn, "/en/about"), 200) =~ "Fixture About"
    refute html_response(get(conn, "/fr/a-propos"), 200) =~ "Fixture About"
    refute html_response(get(conn, "/en/strategy"), 200) =~ "Fixture About"

    Repo.update_all(from(u in User, where: u.id == ^editor.id), set: [superadmin: false])
    assert get(management, preview_path).status == 404
    assert get(conn, preview_path).status == 302

    assert view |> form(form, %{"content" => %{"title" => "Revoked"}}) |> render_submit() ==
             {:error, {:redirect, %{status: 302, to: "/dashboard"}}}

    assert Repo.all(
             from e in Edit,
               where: e.actor_id == ^editor.id,
               order_by: e.revision,
               select: {e.actor_id, e.action}
           ) ==
             [{editor.id, "saved"}, {editor.id, "published"}]
  end

  test "passage review is private until a publisher accepts and publishes it", %{conn: conn} do
    editor = user_fixture() |> Ecto.Changeset.change(superadmin: true) |> Repo.update!()
    other = user_fixture() |> Ecto.Changeset.change(superadmin: true) |> Repo.update!()
    management = log_in_user(build_conn(), editor)
    other_management = log_in_user(build_conn(), other)
    path = "/manage/editorial/strategy/en"
    review = path <> "/review/introduction"

    assert {:ok, view, _} = live(management, path)

    assert view
           |> form("#national-page-form", %{
             "content" => %{"introduction" => "First verified sentence."}
           })
           |> render_submit() =~ "Draft saved"

    assert {:ok, reviewer, _} = live(other_management, review)

    assert render_click(reviewer, "review-comment", %{
             "revision" => "0",
             "kind" => "suggestion",
             "start" => "0",
             "end" => "5",
             "quote" => "First",
             "replacement" => "New",
             "body" => "Use a shorter opening."
           }) =~ "Use a shorter opening."

    assert {:ok, decider, _} = live(management, review)
    page = Repo.get_by!(PauseAiCa.Editorial.Page, slug: :strategy, locale: "en")
    doc = PauseAiCa.Editorial.review_document(page, "introduction")
    id = doc["annotations"] |> List.first() |> Map.fetch!("id")

    assert render_click(decider, "review-accept", %{
             "revision" => Integer.to_string(doc["revision"]),
             "annotation_id" => id
           }) =~ "New verified sentence."

    refute html_response(get(conn, "/en/strategy"), 200) =~ "New verified sentence."
    assert {:ok, publisher, _} = live(management, path)
    assert render_click(publisher, "publish") =~ "Published"
    assert html_response(get(conn, "/en/strategy"), 200) =~ "New verified sentence."
    refute html_response(get(conn, "/en/strategy"), 200) =~ "Use a shorter opening."
  end

  test "home and privacy publish localized copy without removing functional anchors", %{
    conn: conn
  } do
    editor = user_fixture() |> Ecto.Changeset.change(superadmin: true) |> Repo.update!()
    management = log_in_user(build_conn(), editor)

    for {slug, locale, url, value} <- [
          {"home", "en", "/en", "Fixture home introduction."},
          {"privacy", "fr", "/fr/confidentialite", "Introduction de confidentialité."}
        ] do
      path = "/manage/editorial/#{slug}/#{locale}"
      assert {:ok, view, _} = live(management, path)

      view
      |> form("#national-page-form", %{"content" => %{"introduction" => value}})
      |> render_submit()

      preview = html_response(get(management, path <> "/preview"), 200)
      assert preview =~ value
      refute html_response(get(conn, url), 200) =~ value
      render_click(view, "publish")
      public = html_response(get(conn, url), 200)
      assert public =~ value

      for anchor <-
            if(slug == "home",
              do: ~w(belief-check resource-grid home-updates),
              else: ~w(hosting newsletter-privacy local-interest-privacy)
            ) do
        assert public =~ ~s(id="#{anchor}")
      end
    end
  end
end
