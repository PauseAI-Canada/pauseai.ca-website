defmodule PauseAiCa.ChapterPagesTest do
  use PauseAiCa.DataCase, async: false

  import PauseAiCa.AccountsFixtures
  alias PauseAiCa.{Incubators, Volunteers}
  alias PauseAiCa.Accounts.Scope
  alias PauseAiCa.Incubators.ChapterPageEdit

  # CHAPTER-PAGES-01: a chapter manager may save and publish only within their
  # group. The same slug can exist in two chapters. Readers see only the saved
  # publication, and a revoked manager cannot open drafts or publish them.
  test "chapter pages isolate audiences, drafts and publication by group and revision" do
    admin = user_fixture() |> change(superadmin: true) |> Repo.update!() |> Scope.for_user()
    organizer = user_fixture()
    manager = Scope.for_user(organizer)
    toronto = chapter(admin, "Toronto", "toronto")
    ottawa = chapter(admin, "Ottawa", "ottawa")
    {:ok, grant} = Volunteers.assign_manager(admin, toronto.id, organizer.email)

    page = %{
      "slug" => "plan",
      "title" => "Toronto plan",
      "body" => "Public Toronto",
      "navigation_order" => 2
    }

    assert {:error, {:invalid, %{"slug" => :bad_address}}} =
             Incubators.save_chapter_page(manager, toronto.id, nil, 0, %{page | "slug" => "home"})

    assert {:error, :forbidden} = Incubators.save_chapter_page(manager, ottawa.id, nil, 0, page)
    assert {:ok, draft} = Incubators.save_chapter_page(manager, toronto.id, nil, 0, page)
    assert {:ok, _, [^draft]} = Incubators.chapter_pages(manager, toronto.id)
    assert Incubators.published_chapter_pages(toronto.id) == []

    assert {:error, {:invalid, %{"slug" => :address_taken}}} =
             Incubators.save_chapter_page(manager, toronto.id, nil, 0, page)

    assert {:ok, ottawa_draft} =
             Incubators.save_chapter_page(admin, ottawa.id, nil, 0, %{page | "body" => "Ottawa"})

    assert {:ok, _} =
             Incubators.publish_chapter_page(admin, ottawa.id, "plan", ottawa_draft.revision)

    assert {:ok, published} =
             Incubators.publish_chapter_page(manager, toronto.id, "plan", draft.revision)

    assert {:ok, latest} =
             Incubators.save_chapter_page(
               manager,
               toronto.id,
               "plan",
               published.revision,
               %{page | "body" => "Private Toronto"}
             )

    assert {:error, :stale} =
             Incubators.publish_chapter_page(manager, toronto.id, "plan", draft.revision)

    assert [{"plan", %{"body" => "Public Toronto"}}] =
             Incubators.published_chapter_pages(toronto.id)

    assert [{"plan", %{"body" => "Ottawa"}}] = Incubators.published_chapter_pages(ottawa.id)

    assert :ok = Volunteers.revoke_manager(admin, grant.id)
    assert {:error, :forbidden} = Incubators.chapter_pages(manager, toronto.id)

    assert {:error, :forbidden} =
             Incubators.publish_chapter_page(manager, toronto.id, "plan", latest.revision)

    assert Repo.all(
             from e in ChapterPageEdit,
               where: e.page_id == ^latest.id,
               order_by: e.revision,
               select: {e.action, e.content}
           ) == [
             {"saved", draft.draft},
             {"published", published.draft},
             {"saved", latest.draft}
           ]
  end

  test "a second editor reviews a Unicode passage privately and revocation blocks decisions" do
    admin = user_fixture() |> change(superadmin: true) |> Repo.update!() |> Scope.for_user()
    user = user_fixture()
    manager = Scope.for_user(user)
    group = chapter(admin, "Ottawa", "ottawa")
    {:ok, grant} = Volunteers.assign_manager(admin, group.id, user.email)

    attrs = %{
      "slug" => "plan",
      "title" => "Plan",
      "body" => "🍁 Meet Friday",
      "navigation_order" => 1
    }

    {:ok, draft} = Incubators.save_chapter_page(manager, group.id, nil, 0, attrs)

    {:ok, published} =
      Incubators.publish_chapter_page(manager, group.id, draft.slug, draft.revision)

    suggest = %{
      "revision" => "0",
      "kind" => "suggestion",
      "quote" => "Friday",
      "replacement" => "Saturday",
      "body" => "Schedule changed"
    }

    assert {:ok, annotated} =
             Incubators.review_chapter_page(
               admin,
               group.id,
               draft.slug,
               published.revision,
               "comment",
               suggest
             )

    [note] = annotated.review["annotations"]
    decision = %{"revision" => "1", "annotation_id" => note["id"]}

    assert {:error, :stale} =
             Incubators.review_chapter_page(
               manager,
               group.id,
               draft.slug,
               published.revision,
               "accept",
               decision
             )

    assert {:ok, accepted} =
             Incubators.review_chapter_page(
               manager,
               group.id,
               draft.slug,
               annotated.revision,
               "accept",
               decision
             )

    assert accepted.draft["body"] == "🍁 Meet Saturday"
    assert [{"plan", public}] = Incubators.published_chapter_pages(group.id)
    assert public["body"] == "🍁 Meet Friday"
    refute Map.has_key?(public, "annotations")
    :ok = Volunteers.revoke_manager(admin, grant.id)

    assert {:error, :forbidden} =
             Incubators.review_chapter_page(
               manager,
               group.id,
               draft.slug,
               accepted.revision,
               "reply",
               decision
             )
  end

  defp chapter(admin, name, slug) do
    {:ok, group} = Volunteers.create_group(admin, %{name: name})

    {:ok, profile} =
      Incubators.configure(admin, group.id, %{
        "name_en" => name,
        "name_fr" => name,
        "area_served" => "local",
        "fsas" => "M5H",
        "published" => true
      })

    {:ok, draft} =
      Incubators.save_chapter(admin, group.id, profile.revision, %{
        "slug" => slug,
        "en" => name,
        "fr" => ""
      })

    {:ok, _} = Incubators.publish_chapter(admin, group.id, draft.revision)
    group
  end
end
