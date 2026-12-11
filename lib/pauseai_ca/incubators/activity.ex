defmodule PauseAiCa.Incubators.Activity do
  @moduledoc false
  alias PauseAiCa.Repo

  # Each branch filters on the stable group ID before combining the audit streams.
  # Keep unpublished page content and private membership identifiers out of this view.
  @query """
  WITH activity AS (
    SELECT e.id::text AS id, e.action, e.inserted_at, e.actor_id,
           e.membership_id::text, m.display_name AS member_name, e.details->>'title' AS title,
           CASE WHEN e.action = 'delegate' THEN e.details->>'from' END AS old_role,
           CASE e.action WHEN 'delegate' THEN e.details->>'to'
                         WHEN 'member_added' THEN e.details->>'role' END AS new_role,
           NULL::integer AS revision
    FROM incubator_membership_events e
    LEFT JOIN incubator_memberships m ON m.id=e.membership_id AND m.group_id=e.group_id
    WHERE e.group_id=$1::text::uuid
    UNION ALL
    SELECT 'manager-' || n.id::text, 'manager_' || n.action, n.inserted_at, n.actor_id,
           NULL, COALESCE(NULLIF(u.name,''),u.email), NULL, NULL, NULL, NULL
    FROM manager_notifications n LEFT JOIN users u ON u.id=n.user_id
    WHERE n.group_id=$1::text::uuid
    UNION ALL
    SELECT 'legacy-manager-' || m.id::text, 'manager_granted', m.inserted_at, NULL,
           NULL, COALESCE(NULLIF(u.name,''),u.email), NULL, NULL, NULL, NULL
    FROM volunteer_group_managers m LEFT JOIN users u ON u.id=m.user_id
    WHERE m.group_id=$1::text::uuid AND NOT EXISTS (
      SELECT 1 FROM manager_notifications n WHERE n.assignment_id=m.id AND n.action='granted')
    UNION ALL
    SELECT 'homepage-' || e.id::text, 'homepage_' || e.action, e.inserted_at, e.actor_id,
           NULL, NULL, NULL, NULL, NULL, e.revision
    FROM chapter_edits e WHERE e.group_id=$1::text::uuid
    UNION ALL
    SELECT 'page-' || e.id::text, 'page_' || e.action, e.inserted_at, e.actor_id,
           NULL, NULL, p.slug, NULL, NULL, e.revision
    FROM chapter_page_edits e JOIN chapter_pages p ON p.id=e.page_id WHERE p.group_id=$1::text::uuid
  )
  SELECT a.id, a.action, a.inserted_at, a.membership_id, a.member_name,
         COALESCE(NULLIF(u.name,''),u.email), a.title, a.old_role, a.new_role, a.revision
  FROM activity a LEFT JOIN users u ON u.id=a.actor_id
  ORDER BY a.inserted_at DESC NULLS LAST, a.revision DESC NULLS LAST, a.id DESC
  LIMIT 11 OFFSET $2
  """

  def page(group_id, page) do
    %{rows: rows} = Repo.query!(@query, [group_id, (page - 1) * 10])
    {:ok, Enum.map(Enum.take(rows, 10), &event/1), length(rows) > 10}
  end

  defp event([
         id,
         action,
         time,
         membership_id,
         member,
         actor,
         title,
         old_role,
         new_role,
         revision
       ]) do
    %{
      id: id,
      action: action,
      inserted_at: time && DateTime.from_naive!(time, "Etc/UTC"),
      membership_id: membership_id,
      member_name: member,
      actor_name: actor,
      title: title,
      old_role: old_role,
      new_role: new_role,
      revision: revision
    }
  end
end
