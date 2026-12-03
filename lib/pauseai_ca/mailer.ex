defmodule PauseAiCa.Mailer do
  use Swoosh.Mailer, otp_app: :pauseai_ca

  require Logger

  defoverridable deliver_many: 2

  @doc "Authentication-only single delivery, guarded separately from campaign mail."
  def deliver_sign_in(email, user_id) do
    with {:ok, prepared} <- PauseAiCa.MailSafety.prepare_sign_in(email, user_id) do
      send_account_email(prepared, [])
    end
  end

  def deliver_account_access(email, opts) do
    with {:ok, prepared} <- PauseAiCa.MailSafety.prepare(email, opts) do
      send_account_email(prepared, opts)
    end
  end

  defp send_account_email(prepared, opts) do
    config = Application.get_env(:pauseai_ca, :account_mail_transport) || parse_config([])

    if config[:adapter] == Swoosh.Adapters.SMTP do
      PauseAiCa.Mail.DeliveryReceipt.track_account_smtp(prepared, opts, fn id ->
        deliver_account_smtp(prepared, config, id)
      end)
    else
      PauseAiCa.Mail.DeliveryReceipt.track([prepared], opts, fn ->
        instrument(:deliver, %{email: prepared, config: []}, fn ->
          Swoosh.Mailer.deliver(prepared, config)
        end)
      end)
    end
  end

  defp deliver_account_smtp(email, config, id) do
    start = System.monotonic_time(:millisecond)
    Logger.info("Account mail SMTP attempt #{id} started")

    case Swoosh.Mailer.deliver(email, config) do
      {:ok, _receipt} ->
        log_smtp_result(id, start, "accepted")
        {:ok, %{}}

      {:error, {stage, _reason}} when stage in [:no_more_hosts, :retries_exceeded] ->
        log_smtp_result(id, start, "rejected before submission")
        {:error, :smtp_rejected}

      {:error, _reason} ->
        # The connection can close after the relay accepts DATA.
        log_smtp_result(id, start, "unconfirmed")
        {:error, :unknown}
    end
  rescue
    error ->
      Logger.info("Account mail SMTP attempt #{id} exception #{inspect(error.__struct__)}")
      {:error, :unknown}
  end

  defp log_smtp_result(id, start, outcome) do
    elapsed = System.monotonic_time(:millisecond) - start
    Logger.info("Account mail SMTP attempt #{id} #{outcome} after #{elapsed} ms")
  end

  def deliver(email, opts) do
    with {:ok, prepared} <- PauseAiCa.MailSafety.prepare(email, opts) do
      PauseAiCa.Mail.DeliveryReceipt.track([prepared], opts, fn ->
        super(prepared, Keyword.drop(opts, [:admin_actor_id, :newsletter_delivery_id]))
      end)
    end
  end

  def deliver_many(emails, opts) do
    prepared = Enum.map(emails, &PauseAiCa.MailSafety.prepare(&1, opts))

    case Enum.find(prepared, &match?({:error, _}, &1)) do
      nil ->
        emails = Enum.map(prepared, fn {:ok, email} -> email end)

        PauseAiCa.Mail.DeliveryReceipt.track(emails, opts, fn ->
          super(emails, Keyword.drop(opts, [:admin_actor_id, :newsletter_delivery_id]))
        end)

      error ->
        error
    end
  end
end
