defmodule AshLocalize.Test.DataCase do
  @moduledoc false

  # A case for tests that use AshPostgres: each test runs in its own sandboxed
  # transaction, so tests can run at once without seeing each other's rows. Its tests
  # are tagged `:postgres`, which the test helper excludes unless asked for.
  use ExUnit.CaseTemplate

  alias Ecto.Adapters.SQL.Sandbox

  using do
    quote do
      @moduletag :postgres
    end
  end

  setup tags do
    owner = Sandbox.start_owner!(AshLocalize.Test.Repo, shared: not tags[:async])
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    :ok
  end
end
