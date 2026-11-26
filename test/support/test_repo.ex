defmodule AshLocalize.Test.Repo do
  @moduledoc false
  # The repo of the Postgres tests, which run with `mix test --include postgres`.

  use AshPostgres.Repo, otp_app: :ash_localize

  # `collate/2` fails a query through Ash's `error/2` expression, which needs the
  # ash-functions extension.
  def installed_extensions do
    ["ash-functions"]
  end

  def min_pg_version do
    %Version{major: 16, minor: 0, patch: 0}
  end
end
