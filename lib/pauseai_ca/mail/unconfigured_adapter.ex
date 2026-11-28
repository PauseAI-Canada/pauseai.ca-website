defmodule PauseAiCa.Mail.UnconfiguredAdapter do
  @moduledoc false
  use Swoosh.Adapter, required_config: []

  @impl true
  def deliver(_email, _config), do: {:error, :campaign_mail_unconfigured}

  @impl true
  def deliver_many(_emails, _config), do: {:error, :campaign_mail_unconfigured}
end
