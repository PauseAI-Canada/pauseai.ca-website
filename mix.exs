defmodule PauseAiCa.MixProject do
  use Mix.Project

  def project do
    [
      app: :pauseai_ca,
      version: "0.8.61",
      elixir: "~> 1.17",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      compilers: [:phoenix_live_view] ++ Mix.compilers(),
      listeners: [Phoenix.CodeReloader]
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {PauseAiCa.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  def cli do
    [
      preferred_envs: [format: :test, precommit: :test, "ci.test": :test, "test.atdd": :test]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp mail_workflow_dependency do
    case System.get_env("PHOENIX_MAIL_WORKFLOW_PATH") do
      path when is_binary(path) and path != "" ->
        {:phoenix_mail_workflow, path: Path.expand(path)}

      _ ->
        {:phoenix_mail_workflow,
         git: "https://github.com/ogourment/phoenix_mail_workflow-compiled.git",
         ref: "68f62e17fdaaccc7f06da0dfc81aa02786f44acb"}
    end
  end

  defp app_shell_dependency do
    case System.get_env("PHOENIX_APP_SHELL_PATH") do
      path when is_binary(path) and path != "" ->
        {:phoenix_app_shell, path: Path.expand(path)}

      _ ->
        {:phoenix_app_shell,
         git: "https://github.com/ogourment/phoenix_app_shell-compiled.git",
         ref: "09c2501679216ef8b1fb63c32b7a259299f74c28"}
    end
  end

  defp agent_assistant_dependency do
    case System.get_env("PHOENIX_AGENT_ASSISTANT_PATH") do
      path when is_binary(path) and path != "" ->
        {:phoenix_agent_assistant, path: Path.expand(path)}

      _ ->
        {:phoenix_agent_assistant,
         git: "https://github.com/ogourment/phoenix_agent_assistant-compiled.git",
         ref: "3315ddbf2cf86d25d9d1ce97751c09e6bb62e58a"}
    end
  end

  defp data_grid_dependency do
    case System.get_env("PHOENIX_DATA_GRID_PATH") do
      path when is_binary(path) and path != "" ->
        {:phoenix_data_grid, path: Path.expand(path)}

      _ ->
        {:phoenix_data_grid,
         git: "https://github.com/ogourment/phoenix_data_grid-compiled.git",
         ref: "7879f0379b9a5174bbd6eaf64534793fd6078be7"}
    end
  end

  defp deps do
    [
      data_grid_dependency(),
      app_shell_dependency(),
      agent_assistant_dependency(),
      {:argon2_elixir, "~> 4.0"},
      {:phoenix, "~> 1.8.9"},
      {:phoenix_ecto, "~> 4.5"},
      {:ecto_sql, "~> 3.13"},
      {:postgrex, ">= 0.0.0"},
      {:phoenix_html, "~> 4.1"},
      {:plug, "~> 1.20.4"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_live_view, "~> 1.2.0"},
      {:lazy_html, ">= 0.1.0", only: :test},
      acceptance_harness_dependency(),
      mail_workflow_dependency(),
      cms_dependency(),
      donations_dependency(),
      tasks_dependency(),
      community_dependency(),
      crm_dependency(),
      markdown_editor_dependency(),
      {:mdex, "~> 0.13.5"},
      {:phoenix_test_playwright, "~> 0.15.0", only: :test, runtime: false},
      # Match the Playwright 1.62 timeout metadata protocol used by the locked driver.
      {:playwright_ex, "~> 0.8.0", only: :test, runtime: false},
      {:phoenix_live_dashboard, "~> 0.8.3"},
      {:esbuild, "~> 0.10", runtime: Mix.env() == :dev},
      {:tailwind, "~> 0.5", runtime: Mix.env() == :dev},
      {:heroicons,
       github: "tailwindlabs/heroicons",
       tag: "v2.2.0",
       sparse: "optimized",
       app: false,
       compile: false,
       depth: 1},
      {:daisyui,
       github: "saadeghi/daisyui",
       tag: "v5.5.20",
       sparse: "packages/bundle",
       app: false,
       compile: false,
       depth: 1},
      {:gen_smtp, "~> 1.3"},
      {:swoosh, "~> 1.16"},
      {:req, "~> 0.5"},
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:gettext, "~> 1.0"},
      {:jason, "~> 1.2"},
      {:dns_cluster, "~> 0.2.0"},
      {:bandit, "1.14.1"}
    ] ++ cms_web_dependencies()
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to install project dependencies and perform other setup tasks, run:
  #
  #     $ mix setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      setup: ["deps.get", "ecto.setup", "assets.setup", "assets.build"],
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"],
      "test.atdd": [
        "ecto.create --quiet",
        "ecto.migrate --quiet",
        "acceptance.schema_diagram",
        "assets.build",
        "cmd env ATDD=true mix test --only atdd --max-cases 1"
      ],
      "assets.setup": ["tailwind.install --if-missing", "esbuild.install --if-missing"],
      "assets.build": ["compile", "tailwind pauseai_ca", "esbuild pauseai_ca"],
      "assets.deploy": [
        "compile",
        "tailwind pauseai_ca --minify",
        "esbuild pauseai_ca --minify",
        "phx.digest"
      ],
      "ci.test": [
        "format --check-formatted",
        "gettext.extract --check-up-to-date",
        "i18n.check",
        "compile --warnings-as-errors",
        "test"
      ],
      precommit: [
        # Extraction recompiles modules. Complete it before database tasks start the app.
        "format --check-formatted",
        "gettext.extract --check-up-to-date",
        "i18n.check",
        "compile --warnings-as-errors",
        # Use a fresh dependency graph and leave the lockfile unchanged.
        "cmd mix deps.unlock --check-unused",
        "ecto.create --quiet",
        "ecto.migrate --quiet",
        "acceptance.schema_diagram",
        "test"
      ]
    ]
  end

  defp donations_dependency do
    case System.get_env("PHOENIX_DONATIONS_PATH") do
      path when is_binary(path) and path != "" ->
        {:phoenix_donations, path: Path.expand(path)}

      _ ->
        {:phoenix_donations,
         git: "https://github.com/ogourment/phoenix_donations-compiled.git",
         ref: "8dd9bbf57220ceb938e21ceb34f5c61e93801263"}
    end
  end

  defp tasks_dependency do
    case System.get_env("PHOENIX_TASKS_PATH") do
      nil ->
        {:phoenix_tasks,
         git: "https://github.com/ogourment/phoenix_tasks-compiled.git",
         ref: "f4204b41ea2f84aa9c6f64d3b97c4b774b7027d7"}

      path ->
        {:phoenix_tasks, path: path}
    end
  end

  defp community_dependency do
    case System.get_env("PHOENIX_COMMUNITY_PATH") do
      path when is_binary(path) and path != "" ->
        {:phoenix_community, path: path}

      _ ->
        {:phoenix_community,
         git: "https://github.com/ogourment/phoenix_community-compiled.git",
         ref: "d04934009c4c199ca4e9e3a0bda5eabdb0a81646"}
    end
  end

  defp crm_dependency do
    case System.get_env("PHOENIX_CRM_PATH") do
      path when is_binary(path) and path != "" ->
        {:phoenix_crm, path: path}

      _ ->
        {:phoenix_crm,
         git: "https://github.com/ogourment/phoenix_crm-compiled.git",
         ref: "135cbbd3258d72019356c6562ffd3c56125e8229"}
    end
  end

  defp markdown_editor_dependency do
    case System.get_env("PHOENIX_MARKDOWN_EDITOR_PATH") do
      path when is_binary(path) and path != "" ->
        {:phoenix_markdown_editor, path: path}

      _ ->
        {:phoenix_markdown_editor,
         git: "https://github.com/ogourment/phoenix_markdown_editor-compiled.git",
         ref: "79b34277a851bddc415fc236a91f670470056f7b"}
    end
  end

  defp cms_web_dependencies do
    case System.get_env("PHOENIX_CMS_WEB_PATH") do
      path when is_binary(path) and path != "" ->
        unless System.get_env("PHOENIX_CMS_PATH") not in [nil, ""],
          do: raise("PHOENIX_CMS_WEB_PATH requires the matching PHOENIX_CMS_PATH")

        [{:phoenix_cms_web, path: Path.expand(path)}]

      _ ->
        [
          {:phoenix_cms_web,
           git: "https://github.com/ogourment/phoenix_cms-compiled.git",
           ref: "606117e74ca626f07e6140af0b3b9ea1062cc2e3",
           subdir: "packages/phoenix_cms_web"}
        ]
    end
  end

  defp cms_dependency do
    case System.get_env("PHOENIX_CMS_PATH") do
      path when is_binary(path) and path != "" ->
        {:phoenix_cms, path: Path.expand(path), override: true}

      _ ->
        {:phoenix_cms,
         git: "https://github.com/ogourment/phoenix_cms-compiled.git",
         ref: "0ce9fb1b097e20054ea305a600a9e1c05ef7f610",
         override: true}
    end
  end

  defp acceptance_harness_dependency do
    case System.get_env("ACCEPTANCE_HARNESS_PATH") do
      path when is_binary(path) and path != "" ->
        {:acceptance_harness, path: Path.expand(path), override: true}

      _unset ->
        {:acceptance_harness,
         git: "https://github.com/ogourment/acceptance_harness-compiled.git",
         ref: "71100b379dd501c2aa2f08613fbeca98782a54b2"}
    end
  end
end
