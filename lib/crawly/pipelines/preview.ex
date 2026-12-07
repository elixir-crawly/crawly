defmodule Crawly.Pipelines.Preview do
  @moduledoc """
  Keeps the most recent items of a running spider in memory, so you can look at
  them while the crawl goes on, and can forward every item to a process.

  It is meant for development, demos and notebooks (Livebook), where writing
  items to a file and reading the file back is in the way. Items are passed
  on unchanged, so it can be combined with any other item pipeline.

  Read the kept items with `items/1`. They live in the spider's data storage
  worker, so they are gone once the spider stops: use `:notify` to keep
  them.

  ### Options
  - `:limit` (optional, default 200): how many of the most recent items are
    kept.
  - `:notify` (optional): a pid or a registered process name. Every item is
    sent to it as `{:crawly_item, spider_name, item}`. Nothing is sent when
    no process is registered under the name.

  Place it before `Crawly.Pipelines.JSONEncoder` or
  `Crawly.Pipelines.CSVEncoder` to see items as maps.

  ### Example usage in Crawly config
  ```
  pipelines: [
    Crawly.Pipelines.Validate,
    {Crawly.Pipelines.Preview, limit: 50, notify: :books_preview},
    Crawly.Pipelines.JSONEncoder,
    {Crawly.Pipelines.WriteToFile, extension: "jl", folder: "/tmp"}
  ]
  ```

  Then, while the spider runs:
  ```
  Crawly.Pipelines.Preview.items(BooksToScrape)
  #=> [%{title: "A Light in the Attic", ...}, ...]
  ```

  Or, to stream items into the current process (e.g. a Livebook cell):
  ```
  Process.register(self(), :books_preview)
  Crawly.Engine.start_spider(BooksToScrape)

  receive do
    {:crawly_item, BooksToScrape, item} -> item
  end
  ```
  """
  @behaviour Crawly.Pipeline

  require Logger

  @default_limit 200

  @impl Crawly.Pipeline
  def run(item, state, opts \\ []) do
    limit = Keyword.get(opts, :limit, @default_limit)

    notify(Keyword.get(opts, :notify), Map.get(state, :spider_name), item)

    # Items are stored newest first, and reversed in items/1.
    items = Enum.take([item | Map.get(state, __MODULE__, [])], limit)

    {item, Map.put(state, __MODULE__, items)}
  end

  @doc """
  Returns the items kept for the given running spider, oldest first.

  Returns `{:error, :data_storage_worker_not_running}` when the spider is not
  running.
  """
  @spec items(module()) :: [map()] | {:error, term()}
  def items(spider_name) do
    case Crawly.DataStorage.inspect(spider_name, __MODULE__) do
      {:inspect, nil} -> []
      {:inspect, items} -> Enum.reverse(items)
      {:error, _reason} = error -> error
    end
  end

  defp notify(nil, _spider_name, _item), do: :ok

  defp notify(pid, spider_name, item) when is_pid(pid) do
    send(pid, {:crawly_item, spider_name, item})
    :ok
  end

  defp notify(name, spider_name, item) when is_atom(name) do
    case Process.whereis(name) do
      nil -> :ok
      pid -> notify(pid, spider_name, item)
    end
  end

  defp notify(other, _spider_name, _item) do
    Logger.error("Invalid :notify option for Preview: #{inspect(other)}")
    :ok
  end
end
