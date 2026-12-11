defmodule PauseAiCa.Repo.Migrations.QueuePendingManagerGrants do
  use Ecto.Migration

  # Account notifications were requested before these manager grants.
  # Enqueue only active roster grants corroborated by an actor's audit event
  # in the same transaction. Enrollment can emit two events for one grant.
  def up, do: execute(backfill_sql())

  def backfill_sql do
    """
    INSERT INTO manager_notifications
      (id, assignment_id, user_id, actor_id, group_name, action, status, inserted_at, updated_at)
    SELECT gen_random_uuid(), grant_row.id, grant_row.user_id, audit.actor_id,
           groups.name, 'granted', 'queued', audit.inserted_at, now() AT TIME ZONE 'UTC'
    FROM volunteer_group_managers AS grant_row
    JOIN volunteer_groups AS groups ON groups.id = grant_row.group_id
    JOIN incubator_memberships AS member
      ON (member.group_id, member.user_id) = (grant_row.group_id, grant_row.user_id)
    JOIN LATERAL (
      SELECT event.actor_id, event.inserted_at
      FROM incubator_membership_events AS event
      WHERE event.membership_id = member.id AND event.group_id = grant_row.group_id
        AND event.actor_id IS NOT NULL AND event.xmin = grant_row.xmin
        AND ((event.action = 'member_added' AND event.details->>'role' = 'manager')
          OR (event.action = 'delegate' AND event.details->>'to' = 'manager'))
      ORDER BY event.inserted_at, event.id LIMIT 1
    ) AS audit ON true
    WHERE grant_row.inserted_at >= timestamp '2026-11-28 18:36:00'
      AND member.status IN ('approved','admitted') AND member.role = 'manager'
    ON CONFLICT (assignment_id, action) DO NOTHING
    """
  end

  # Existing notifications share the delivery ledger; retain their outcomes.
  def down, do: :ok
end
