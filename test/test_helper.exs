# The Ets data layer logs each write at :debug; keep test output to signal only.
Logger.configure(level: :warning)

# `:phone_number` and `:postal_address` need libphonenumber and libpostal. When
# those are absent the types are not compiled and neither are their tests — see
# native_deps/0 in mix.exs — so say so rather than quietly reporting a short run.
unless Code.ensure_loaded?(Localize.PhoneNumber) and Code.ensure_loaded?(Localize.Address) do
  IO.puts(:stderr, """
  \n\e[33mlibphonenumber/libpostal absent: :phone_number and :postal_address tests \
  are not being run. Install both, or set ASH_LOCALIZE_NATIVE=1 to fail instead \
  of skip.\e[0m
  """)
end

# Tests tagged :postgres need a PostgreSQL server. They run with
# `mix test --include postgres`, as ash-ci does, and are skipped otherwise.
ExUnit.start(exclude: [:postgres])

postgres? =
  Enum.any?(ExUnit.configuration()[:include] || [], fn
    :postgres -> true
    {:postgres, _value} -> true
    _other -> false
  end)

if postgres? do
  {:ok, _pid} = AshLocalize.Test.Repo.start_link()
  Ecto.Adapters.SQL.Sandbox.mode(AshLocalize.Test.Repo, :manual)
else
  IO.puts(:stderr, """
  \n\e[33mPostgres tests are not being run. Run `mix test --include postgres` with a \
  PostgreSQL server, after `MIX_ENV=test mix ash_postgres.create` and \
  `MIX_ENV=test mix ash_postgres.migrate`.\e[0m
  """)
end
