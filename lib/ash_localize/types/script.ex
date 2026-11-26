defmodule AshLocalize.Types.Script do
  @moduledoc """
  An `Ash.Type` for a CLDR-validated [ISO 15924](https://www.unicode.org/iso15924/)
  script (writing system) code.

  Stored as a title-cased string, so it works on every Ash data layer. Casting checks
  the value against CLDR's script validity data via Localize and stores the canonical
  form: `"latn"` becomes `"Latn"`, `:hant` becomes `"Hant"`.

  Referenced as `:script` once the short type names are registered — see the README.
  """

  use AshLocalize.CodeType, message: "is not a valid script"

  @impl true
  def cast_code(value, _constraints) do
    case Localize.validate_script(value) do
      {:ok, code} -> {:ok, Atom.to_string(code)}
      {:error, _reason} -> code_error()
    end
  end
end
