defmodule PauseAiCa.Chat.SlackTasks do
  @moduledoc "Private slash-command replies for a linked organizer in a group channel."
  import Ecto.Query
  alias PauseAiCa.{Repo, Tasks}
  alias PauseAiCa.Chat.{Slack, SlackLink}
  import PhoenixTasks.Slack, only: [private: 1]

  def reply(%{
        "command" => "/pai",
        "team_id" => team,
        "api_app_id" => app,
        "user_id" => user,
        "channel_id" => channel,
        "trigger_id" => trigger,
        "text" => text
      })
      when byte_size(trigger) in 1..500 and byte_size(text) <= 1000 do
    config = Application.get_env(:pauseai_ca, :slack, %{})

    with true <- Slack.configured?() and Application.get_env(:pauseai_ca, :tasks_enabled, false),
         true <- team == config[:team_id] and app == config[:app_id] and app != "",
         %{"group_id" => group} <- get_in(config, [:channel_audiences, channel]),
         {:ok, scope, link} <- Slack.task_actor(team, user, channel),
         true <- Enum.any?(Tasks.groups(scope), &(&1.id == group)) do
      key = "slack:" <> Base.url_encode64(:crypto.hash(:sha256, trigger), padding: false)
      # Check the same live identity again after the provider round trip.
      case Repo.transaction(fn ->
             current =
               Repo.one(
                 from l in SlackLink,
                   where:
                     l.id == ^link.id and l.active and l.revision == ^link.revision and
                       l.provider_user_id == ^user,
                   lock: "FOR SHARE"
               )

             if !current, do: Repo.rollback(:unlinked)

             context = %{
               scope: scope,
               group: group,
               actor: scope.user.id,
               prefix: "/pai",
               store: Tasks
             }

             case PhoenixTasks.Slack.command(context, String.trim(text), key) do
               {:error, reason} -> Repo.rollback(reason)
               message -> message
             end
           end) do
        {:ok, message} -> private(message)
        {:error, _} -> private("Task unavailable. Run /pai mine to check your current tasks.")
      end
    else
      _ -> unavailable()
    end
  end

  def reply(_), do: unavailable()

  defp unavailable, do: private("Tasks are unavailable for this account or channel.")
end
