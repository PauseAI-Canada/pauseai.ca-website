defmodule PauseAiCaWeb.EditorialHistoryTest do
  use PauseAiCaWeb.ConnCase, async: false

  import PauseAiCa.AccountsFixtures
  import Phoenix.LiveViewTest

  alias PauseAiCa.{Editorial, Repo}
  alias PauseAiCa.Accounts.Scope
  alias PauseAiCaWeb.EditorialCopy

  test "editor compares two attributed national revisions and browses older edits", %{conn: conn} do
    editor =
      user_fixture()
      |> Ecto.Changeset.change(superadmin: true, name: "Page editor")
      |> Repo.update!()

    management = log_in_user(conn, editor)
    scope = Scope.for_user(editor)
    type = EditorialCopy.content_type(:about, "en")
    path = "/manage/editorial/about/en"
    history = path <> "/history"

    assert {:ok, view, _} = live(management, path)
    assert has_element?(view, "a[href='#{history}']", "Version history")
    assert {:ok, _, empty} = live(management, history)
    assert empty =~ ~s(id="national-history-empty")

    for version <- 1..22 do
      assert {:ok, _} =
               Editorial.save(scope, :about, "en", version - 1, type, %{
                 "title" => "Title #{version}."
               })
    end

    assert {:ok, _} = Editorial.publish(scope, :about, "en", 22)
    assert {:ok, timeline, _} = live(management, history)
    assert has_element?(timeline, "#national-history-version-23", "Page editor")
    assert has_element?(timeline, "#national-history-version-23", "Published")
    assert has_element?(timeline, "#national-history-version-4")
    refute has_element?(timeline, "#national-history-version-3")
    assert has_element?(timeline, "a[href='#{history}?before=4']", "Earlier revisions")

    assert {:ok, older, _} = live(management, history <> "?before=4")
    assert has_element?(older, "#national-history-version-3")
    refute has_element?(older, "#national-history-version-4")
    assert has_element?(older, "#national-history-compare input[name=before][value='4']")

    assert {:ok, comparison, _} = live(management, history <> "?from=5&to=10")
    assert has_element?(comparison, "#national-history-diff", "Title 5.")
    assert has_element?(comparison, "#national-history-diff", "Title 10.")

    assert {:ok, french, _} = live(management, "/manage/editorial/about/fr/history?from=5&to=10")
    assert has_element?(french, "#national-history-empty")
    refute has_element?(french, "#national-history-diff")

    assert {:ok, invalid, _} = live(management, history <> "?from=5&to=9999999999999999999")
    refute has_element?(invalid, "#national-history-diff")

    Repo.update!(Ecto.Changeset.change(editor, superadmin: false))
    assert {:error, {:redirect, %{to: "/dashboard"}}} = live(management, history)
    assert get(build_conn(), history).status == 302
  end
end
