defmodule PauseAiCa.AccountMailRuntimeTest do
  use PauseAiCa.DataCase, async: false
  import PauseAiCa.AccountsFixtures

  alias PauseAiCa.{Accounts, Mailer, Repo}
  alias PauseAiCa.Mail.DeliveryReceipt

  @keys ~w(PAUSEAI_AUTH_SMTP_MODE PAUSEAI_AUTH_SMTP_HOST PAUSEAI_AUTH_SMTP_PORT
    PAUSEAI_AUTH_SMTP_USERNAME PAUSEAI_AUTH_SMTP_PASSWORD_FILE PAUSEAI_AUTH_POSTAL_ADDRESS
    PAUSEAI_AUTH_PHONE PAUSEAI_AUTH_COMPLAINTS_NAME PHX_HOST PHX_SERVER PAUSEAI_CA_DISPLAY_ENV
    PAUSEAI_CA_DEPLOYMENT_HISTORY_PATH DATABASE_URL SECRET_KEY_BASE BREVO_API_KEY)

  setup do
    previous = Map.new(@keys, &{&1, System.get_env(&1)})
    Enum.each(@keys, &System.delete_env/1)

    System.put_env(%{
      "PAUSEAI_CA_DEPLOYMENT_HISTORY_PATH" => "/tmp/account-mail-test.jsonl",
      "DATABASE_URL" => "ecto://localhost/account_mail_test",
      "SECRET_KEY_BASE" => String.duplicate("test", 24),
      "PHX_SERVER" => "true"
    })

    on_exit(fn ->
      Enum.each(previous, fn
        {key, nil} -> System.delete_env(key)
        {key, value} -> System.put_env(key, value)
      end)
    end)

    :ok
  end

  test "account SMTP can boot without Brevo or external submission credentials" do
    for {deployment, host, port} <- [
          {"staging", "staging.pauseai.ca", 25251},
          {"production", "pauseai.ca", 25252}
        ] do
      set_relay(deployment, host, port)
      config = runtime()

      assert config[:account_mail_transport] == [
               adapter: Swoosh.Adapters.SMTP,
               relay: "127.0.0.1",
               port: port,
               auth: :never,
               tls: :never,
               no_mx_lookups: true,
               retries: 0
             ]

      assert config[Mailer][:adapter] == PauseAiCa.Mail.UnconfiguredAdapter
      refute config[:account_mail_identity]
    end
  end

  test "the release rejects cross-environment ports, non-loopback and unknown endpoints" do
    for {deployment, host, relay, port} <- [
          {"staging", "staging.pauseai.ca", "127.0.0.1", 25252},
          {"production", "pauseai.ca", "127.0.0.1", 25251},
          {"staging", "pauseai.ca", "127.0.0.1", 25251},
          {"unknown", "staging.pauseai.ca", "127.0.0.1", 25251},
          {"staging", "staging.pauseai.ca", "mail.example.org", 25251},
          {"staging", "staging.pauseai.ca", "localhost", 25251}
        ] do
      set_relay(deployment, host, port)
      System.put_env("PAUSEAI_AUTH_SMTP_HOST", relay)
      assert_raise RuntimeError, fn -> runtime() end
    end

    set_relay("staging", "staging.pauseai.ca", 25251)
    System.put_env("PAUSEAI_AUTH_SMTP_MODE", "unknown")
    assert_raise RuntimeError, fn -> runtime() end
  end

  @tag :tmp_dir
  test "authenticated submission preserves TLS, password-file and sender identity requirements",
       %{tmp_dir: dir} do
    secret = Path.join(dir, "synthetic-password")
    File.write!(secret, "test-secret\n")

    System.put_env(%{
      "PAUSEAI_AUTH_SMTP_HOST" => "smtp.example.org",
      "PAUSEAI_AUTH_SMTP_USERNAME" => "sender@example.org",
      "PAUSEAI_AUTH_SMTP_PASSWORD_FILE" => secret,
      "PAUSEAI_AUTH_POSTAL_ADDRESS" => "Synthetic address",
      "PAUSEAI_AUTH_PHONE" => "Synthetic phone",
      "PAUSEAI_AUTH_COMPLAINTS_NAME" => "Synthetic contact"
    })

    config = runtime()
    transport = config[:account_mail_transport]
    assert transport[:tls] == :always and transport[:auth] == :always
    assert transport[:port] == 587 and transport[:password] == "test-secret"
    assert transport[:tls_options][:verify] == :verify_peer
    assert transport[:tls_options][:server_name_indication] == ~c"smtp.example.org"
    assert config[:account_mail_identity] =~ "Synthetic address"
    System.put_env("PAUSEAI_AUTH_PHONE", "")
    assert_raise RuntimeError, ~r/complete sender contact details/, fn -> runtime() end
  end

  test "the default provider remains available when account SMTP is absent" do
    System.put_env("BREVO_API_KEY", "test-key")
    assert runtime()[Mailer][:adapter] == Swoosh.Adapters.Brevo
    refute runtime()[:account_mail_transport]
  end

  test "magic link reaches an isolated SMTP listener and records its acceptance" do
    set_relay("staging", "staging.pauseai.ca", 25251)
    options = runtime()[:account_mail_transport]

    {:ok, listener} =
      :gen_tcp.listen(0, [:binary, ip: {127, 0, 0, 1}, active: false, packet: :line])

    {:ok, port} = :inet.port(listener)
    on_exit(fn -> :gen_tcp.close(listener) end)
    receiver = Task.async(fn -> receive_submission(listener) end)
    original = Application.fetch_env(:pauseai_ca, :account_mail_transport)

    on_exit(fn ->
      case original do
        {:ok, config} -> Application.put_env(:pauseai_ca, :account_mail_transport, config)
        :error -> Application.delete_env(:pauseai_ca, :account_mail_transport)
      end
    end)

    # Use a per-test TCP port. Runtime isolation of the deployed ports is tested above.
    Application.put_env(:pauseai_ca, :account_mail_transport, Keyword.put(options, :port, port))
    user = unconfirmed_user_fixture()

    assert {:ok, confirmation_mail} =
             Accounts.deliver_login_instructions(user, fn token ->
               "https://example.org/users/log-in/#{token}"
             end)

    {recipient, message} = Task.await(receiver)
    assert recipient =~ user.email
    {"multipart", "alternative", _, _, parts} = :mimemail.decode(message, encoding: :none)
    {"text", "plain", _, _, plain} = Enum.find(parts, &match?({"text", "plain", _, _, _}, &1))
    [_, token] = Regex.run(~r{https://example\.org/users/log-in/([a-zA-Z0-9_-]+)}, plain)
    assert {:ok, {confirmed, _}} = Accounts.login_user_by_magic_link(token)
    assert confirmed.id == user.id and not is_nil(confirmed.confirmed_at)
    assert {:error, :not_found} = Accounts.login_user_by_magic_link(token)

    assert %DeliveryReceipt{state: "accepted"} =
             Repo.get_by!(DeliveryReceipt,
               subject: confirmation_mail.subject,
               recipients: [user.email]
             )
  end

  defp receive_submission(listener) do
    {:ok, socket} = :gen_tcp.accept(listener, 5000)
    :ok = :gen_tcp.send(socket, "220 test.local SMTP\r\n")

    for {command, reply} <- [{"EHLO ", "250 test.local"}, {"MAIL FROM:", "250 OK"}] do
      {:ok, line} = :gen_tcp.recv(socket, 0, 5000)
      assert String.starts_with?(String.upcase(line), command)
      :ok = :gen_tcp.send(socket, reply <> "\r\n")
    end

    {:ok, recipient} = :gen_tcp.recv(socket, 0, 5000)
    assert String.starts_with?(String.upcase(recipient), "RCPT TO:")
    :ok = :gen_tcp.send(socket, "250 OK\r\n")
    assert {:ok, "DATA\r\n"} = :gen_tcp.recv(socket, 0, 5000)
    :ok = :gen_tcp.send(socket, "354 End with a dot\r\n")

    message =
      Stream.repeatedly(fn ->
        {:ok, line} = :gen_tcp.recv(socket, 0, 5000)
        line
      end)
      |> Enum.take_while(&(&1 != ".\r\n"))
      |> IO.iodata_to_binary()

    :ok = :gen_tcp.send(socket, "250 queued local-check\r\n")
    :gen_tcp.close(socket)
    {recipient, message}
  end

  defp set_relay(deployment, host, port) do
    System.put_env(%{
      "PAUSEAI_CA_DISPLAY_ENV" => deployment,
      "PHX_HOST" => host,
      "PAUSEAI_AUTH_SMTP_MODE" => "local_postfix",
      "PAUSEAI_AUTH_SMTP_HOST" => "127.0.0.1",
      "PAUSEAI_AUTH_SMTP_PORT" => Integer.to_string(port)
    })
  end

  defp runtime do
    Config.Reader.read!("config/runtime.exs", env: :prod, target: :host)
    |> Keyword.fetch!(:pauseai_ca)
  end
end
