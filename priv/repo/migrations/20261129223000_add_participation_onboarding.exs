defmodule PauseAiCa.Repo.Migrations.AddParticipationOnboarding do
  use Ecto.Migration

  def change do
    alter table(:participation_requests) do
      add :onboarding_status, :string, null: false, default: "new"
      add :account_invited_at, :utc_datetime_usec
    end

    execute(
      "UPDATE participation_requests SET onboarding_status = 'in_followup' WHERE followup_owner_id IS NOT NULL",
      "SELECT 1"
    )

    create constraint(:participation_requests, :valid_onboarding_status,
             check: "onboarding_status IN ('new', 'in_followup', 'met', 'onboarded', 'closed')"
           )

    create index(
             :participation_requests,
             ["(context->>'incubator_group_id')", "confirmed_at DESC", "id DESC"],
             name: :participation_local_group_confirmed_idx,
             where: "state = 'confirmed' AND local_kind IS NOT NULL AND withdrawn_at IS NULL"
           )

    alter table(:volunteer_invitations) do
      modify :signup_id, :binary_id, null: true, from: {:binary_id, null: false}

      add :participation_request_id,
          references(:participation_requests, type: :binary_id, on_delete: :delete_all)
    end

    execute(
      "SELECT 1",
      "DELETE FROM volunteer_invitations WHERE participation_request_id IS NOT NULL"
    )

    create unique_index(:volunteer_invitations, [:participation_request_id])

    create constraint(:volunteer_invitations, :exactly_one_invitation_source,
             check: "num_nonnulls(signup_id, participation_request_id) = 1"
           )
  end
end
