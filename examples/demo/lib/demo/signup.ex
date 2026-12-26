# region: changeset
defmodule Demo.Signup do
  @moduledoc "A signup, validated by an Ecto changeset."
  use Ecto.Schema

  import Ecto.Changeset

  embedded_schema do
    field(:email, :string)
    field(:password, :string, virtual: true)

    embeds_many :guests, Guest, on_replace: :delete do
      field(:name, :string)
    end
  end

  @doc "Checks the params of the signup form."
  def changeset(signup, params) do
    signup
    |> cast(params, [:email, :password])
    |> validate_required([:email])
    |> cast_embed(:guests,
      # The island's `lines.add()`, `move()` and `row.remove()` send these two params.
      with: fn guest, params -> guest |> cast(params, [:name]) |> validate_required([:name]) end,
      sort_param: :guests_sort,
      drop_param: :guests_drop
    )
  end
end

# endregion
