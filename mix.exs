defmodule Crawly.Mixfile do
  use Mix.Project

  @source_url "https://github.com/elixir-crawly/crawly"
  @version "0.19.0"

  def project do
    [
      app: :crawly,
      version: @version,
      name: "Crawly",
      elixir: "~> 1.18",
      package: package(),
      start_permanent: Mix.env() == :prod,
      elixirc_paths: elixirc_paths(Mix.env()),
      docs: docs(),
      deps: deps(),
      elixirc_options: [warnings_as_errors: true]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test"]
  defp elixirc_paths(_), do: ["lib"]
  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger, :sasl, :httpoison],
      mod: {Crawly.Application, []}
    ]
  end

  defp package() do
    [
      # This option is only needed when you don't want to use the OTP
      # application name
      name: "crawly",
      description: "High-level web crawling & scraping framework for Elixir.",
      licenses: ["Apache-2.0"],
      links: %{
        "GitHub" => @source_url
      }
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:httpoison, "~> 3.0"},
      {:elixir_uuid, "~> 1.2"},
      {:gollum, "~> 0.6.0", hex: :new_gollum},
      {:plug_cowboy, "~> 2.7"},
      {:cowlib, "~> 2.20"},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.38", only: :dev, runtime: false},
      {:mdex, "~> 0.2", only: :dev, runtime: false},
      {:meck, "~> 1.2", only: :test},
      {:excoveralls, "~> 0.18", only: :test},
      {:yaml_elixir, "~> 2.9"},
      {:ex_json_schema, "~> 0.11.1"},
      # Add floki only for crawly standalone release
      {:floki, "~> 0.38.0", only: [:dev, :test, :standalone_crawly]},
      {:logger_backends, "~> 1.0"},
      {:logger_file_backend, "~> 0.1", only: [:test, :dev, :standalone_crawly]}
    ]
  end

  defp docs do
    [
      assets: %{"documentation/assets" => "assets"},
      logo: "documentation/assets/logo.png",
      extras: extras(),
      main: "readme",
      source_url: @source_url,
      source_ref: @version,
      formatters: ["html"],
      groups_for_modules: [
        "Building Spiders": [
          Crawly.Response,
          Crawly.Request,
          Crawly.Spider,
          Crawly.ParsedItem
        ],
        "Middlewares and Pipelines": ~r"Crawly\.(Pipeline|Middlewares)(.*)",
        "Under the Hood": [
          Crawly.Engine,
          Crawly.Manager,
          Crawly.Worker,
          Crawly.DataStorage,
          Crawly.DataStorage.Worker,
          Crawly.RequestsStorage,
          Crawly.RequestsStorage.Worker
        ]
      ],
      nest_modules_by_prefix: [
        Crawly.Middlewares,
        Crawly.Pipelines
      ]
    ]
  end

  defp extras do
    [
      "documentation/basic_concepts.md",
      "documentation/configuration.md",
      "documentation/http_api.md",
      "documentation/ethical_aspects.md",
      "documentation/experimental_ui.md",
      "documentation/standalone_crawly.md",
      "documentation/spiders_in_yml.md",
      "documentation/quickstart.livemd": [title: "Quickstart in Livebook"],
      "documentation/json_api.livemd": [title: "Scraping a paginated JSON API"],
      "CHANGELOG.md": [title: "Changelog"],
      LICENSE: [title: "License"],
      "README.md": [title: "Introduction", file: "readme"]
    ]
  end
end
