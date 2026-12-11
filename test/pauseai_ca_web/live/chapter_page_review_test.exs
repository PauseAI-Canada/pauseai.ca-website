defmodule PauseAiCaWeb.ChapterPageReviewTest do
  use PauseAiCaWeb.ConnCase, async: false
  import Phoenix.LiveViewTest
  import PauseAiCa.AccountsFixtures
  alias PauseAiCa.{Incubators, Repo, Volunteers}
  alias PauseAiCa.Accounts.Scope

  test "two editors review the saved chapter draft before publishing" do
    owner = user_fixture() |> Ecto.Changeset.change(superadmin: true) |> Repo.update!()
    other = user_fixture()
    admin = Scope.for_user(owner)
    {:ok, group} = Volunteers.create_group(admin, %{name: "Ottawa"})

    {:ok, profile} =
      Incubators.configure(admin, group.id, %{
        "name_en" => "Ottawa",
        "name_fr" => "Ottawa",
        "area_served" => "local",
        "fsas" => "K1A",
        "published" => true
      })

    {:ok, home} =
      Incubators.save_chapter(admin, group.id, profile.revision, %{
        "slug" => "ottawa",
        "en" => "Ottawa",
        "fr" => ""
      })

    {:ok, _} = Incubators.publish_chapter(admin, group.id, home.revision)
    {:ok, grant} = Volunteers.assign_manager(admin, group.id, other.email)

    {:ok, page} =
      Incubators.save_chapter_page(admin, group.id, nil, 0, %{
        "slug" => "plan",
        "title" => "Plan",
        "body" => "Gather Friday",
        "navigation_order" => 1
      })

    base = "/manage/groups/#{group.id}/pages/#{page.slug}"
    manager_conn = log_in_user(build_conn(), other)
    assert {:ok, editor, _} = live(manager_conn, base <> "?locale=en")
    assert has_element?(editor, "a[href*='/pages/plan/review']")
    assert {:ok, reviewer, _} = live(manager_conn, base <> "/review?locale=en")
    assert has_element?(reviewer, "#chapter-document-review-composer")

    params = %{
      "kind" => "suggestion",
      "revision" => "0",
      "quote" => "Friday",
      "body" => "Date changed",
      "replacement" => "Saturday"
    }

    html = render_submit(reviewer, "review-comment", params)
    assert html =~ "Date changed"

    assert {:ok, decision, html} =
             live(log_in_user(build_conn(), owner), base <> "/review?locale=en")

    assert html =~ "Saturday"
    assert {:ok, _, [reviewed]} = Incubators.chapter_pages(admin, group.id)
    [annotation] = reviewed.review["annotations"]

    render_click(decision, "review-accept", %{
      "annotation_id" => annotation["id"],
      "revision" => "1"
    })

    assert Incubators.published_chapter_pages(group.id) == []
    assert {:ok, view, _} = live(manager_conn, base <> "?locale=en")
    assert has_element?(view, "a[href*='/pages/plan/history']", "Version history")

    view
    |> form("#chapter-page-form", %{"content" => %{"body" => "Gather Saturday at noon"}})
    |> put_submitter("#publish-chapter-page")
    |> render_submit()

    assert [{"plan", %{"body" => "Gather Saturday at noon"}}] =
             Incubators.published_chapter_pages(group.id)

    assert {:ok, history, _} = live(manager_conn, base <> "/history?from=1&to=4")
    assert has_element?(history, "#chapter-history-diff", "Gather Friday")
    assert has_element?(history, "#chapter-history-diff", "Gather Saturday at noon")
    assert has_element?(history, "#chapter-history-version-4", "Published")

    :ok = Volunteers.revoke_manager(admin, grant.id)
    assert {:error, {:redirect, _}} = live(manager_conn, base <> "/history?from=1&to=4")

    assert {:error, {:redirect, _}} =
             render_click(reviewer, "review-resolve", %{
               "annotation_id" => annotation["id"],
               "revision" => "1"
             })
  end
end
