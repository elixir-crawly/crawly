defmodule Pipelines.PreviewTest do
  use ExUnit.Case, async: false

  alias Crawly.Pipelines.Preview

  @state %{spider_name: PreviewTestSpider, crawl_id: "test"}

  defp run_items(pipelines, items, state \\ @state) do
    Enum.reduce(items, state, fn item, state ->
      {^item, state} = Crawly.Utils.pipe(pipelines, item, state)
      state
    end)
  end

  defp kept(state), do: Map.fetch!(state, Preview)

  test "items pass through unchanged and are kept" do
    state = run_items([Preview], [%{id: 1}, %{id: 2}])

    assert kept(state) == [%{id: 2}, %{id: 1}]
  end

  test "the most recent items are kept" do
    items = for id <- 1..5, do: %{id: id}
    state = run_items([{Preview, limit: 2}], items)

    assert kept(state) == [%{id: 5}, %{id: 4}]
  end

  test "the default limit is 200" do
    items = for id <- 1..205, do: %{id: id}
    state = run_items([Preview], items)

    assert length(kept(state)) == 200
  end

  test "notify sends every item to a pid" do
    run_items([{Preview, notify: self()}], [%{id: 1}, %{id: 2}])

    assert_received {:crawly_item, PreviewTestSpider, %{id: 1}}
    assert_received {:crawly_item, PreviewTestSpider, %{id: 2}}
  end

  test "notify sends every item to a registered name" do
    Process.register(self(), :preview_test_listener)

    run_items([{Preview, notify: :preview_test_listener}], [%{id: 1}])

    assert_received {:crawly_item, PreviewTestSpider, %{id: 1}}
  end

  test "notify ignores a name nobody registered" do
    run_items([{Preview, notify: :preview_test_nobody}], [%{id: 1}])
    refute_received {:crawly_item, _, _}
  end

  describe "items/1" do
    setup do
      :meck.expect(PreviewTestSpider, :override_settings, fn ->
        [pipelines: [{Preview, limit: 3}]]
      end)

      {:ok, pid} = Crawly.DataStorage.start_worker(PreviewTestSpider, "id")

      on_exit(fn ->
        :meck.unload()
        DynamicSupervisor.terminate_child(Crawly.DataStorage.WorkersSup, pid)
      end)

      :ok
    end

    test "returns the kept items of a running spider, oldest first" do
      assert Preview.items(PreviewTestSpider) == []

      for id <- 1..4, do: Crawly.DataStorage.store(PreviewTestSpider, %{id: id})

      assert Preview.items(PreviewTestSpider) == [%{id: 2}, %{id: 3}, %{id: 4}]
    end
  end

  test "items/1 returns an error when the spider is not running" do
    assert Preview.items(PreviewNotRunningSpider) ==
             {:error, :data_storage_worker_not_running}
  end
end

defmodule PreviewTestSpider do
  def override_settings, do: []
end
