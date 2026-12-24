defmodule Gizzard.TestApp.Islands do
  @moduledoc false
  # Hand-written hosts, as the planned macros will generate them from a declaration. Every prop has its own
  # interpolation, so LiveView can resend one without the others.
  use Phoenix.Component

  alias Gizzard.Island
  alias Gizzard.Island.Prop

  @user %{id: :integer, name: :string, address: %{city: :string, zip: {:nullable, :string}}}
  @row %{id: :string, name: :string, qty: :integer, tags: {:list, :string}}

  @probe %Island{
    name: :probe,
    file: __ENV__.file,
    props: [
      %Prop{name: :currency, type: :string, line: __ENV__.line},
      %Prop{name: :count, type: :integer, line: __ENV__.line},
      %Prop{name: :ratio, type: :float, line: __ENV__.line},
      %Prop{name: :flag, type: :boolean, line: __ENV__.line},
      %Prop{name: :mode, type: :atom, line: __ENV__.line},
      %Prop{name: :note, type: {:nullable, :string}, line: __ENV__.line},
      %Prop{name: :user, type: {:nullable, @user}, line: __ENV__.line},
      %Prop{name: :items, type: {:list, @row}, line: __ENV__.line},
      %Prop{name: :open_items, type: {:list, %{id: :string, name: :string}}, line: __ENV__.line},
      %Prop{name: :title, type: :string, line: __ENV__.line},
      %Prop{name: :tags, type: {:list, :string}, line: __ENV__.line}
    ]
  }

  @rows %Island{name: :rows, props: [%Prop{name: :items, type: {:list, @row}}]}

  # Rows identified by a field other than `id`.
  @coded_rows %Island{
    name: :coded_rows,
    props: [
      %Prop{
        name: :items,
        key: :code,
        type: {:list, %{code: :string, name: :string, qty: :integer}}
      }
    ]
  }

  @counter %Island{
    name: :counter,
    props: [%Prop{name: :label, type: :string}, %Prop{name: :count, type: :integer}]
  }

  # The same island after its declaration gained a prop, while the browser bundle was not rebuilt.
  @stale_counter %{@counter | props: @counter.props ++ [%Prop{name: :step, type: :integer}]}

  @boom_render %Island{
    name: :boom_render,
    props: [%Prop{name: :count, type: :integer}, %Prop{name: :fail_at, type: :integer}]
  }

  @boom_effect %Island{name: :boom_effect, props: [%Prop{name: :count, type: :integer}]}

  @slow %Island{name: :slow, props: [%Prop{name: :label, type: :string}]}

  @doc false
  def declarations,
    do: [@probe, @rows, @coded_rows, @counter, @boom_render, @boom_effect, @slow]

  attr :id, :string, default: "probe"
  attr :class, :string, default: nil
  attr :currency, :string, required: true
  attr :count, :integer, required: true
  attr :ratio, :float, required: true
  attr :flag, :boolean, required: true
  attr :mode, :atom, required: true
  attr :note, :any, required: true
  attr :user, :any, required: true
  attr :items, :list, required: true
  attr :open_items, :list, required: true
  attr :title, :string, required: true
  attr :tags, :list, required: true

  def probe(assigns) do
    ~H"""
    <solid-island
      id={@id}
      class={@class}
      data-class={@class}
      phx-hook="Gizzard"
      phx-update="ignore"
      data-name="probe"
      data-schema={Island.schema(declaration(:probe))}
      data-p-currency={Island.encode!(declaration(:probe), @id, :currency, @currency)}
      data-p-count={Island.encode!(declaration(:probe), @id, :count, @count)}
      data-p-ratio={Island.encode!(declaration(:probe), @id, :ratio, @ratio)}
      data-p-flag={Island.encode!(declaration(:probe), @id, :flag, @flag)}
      data-p-mode={Island.encode!(declaration(:probe), @id, :mode, @mode)}
      data-p-note={Island.encode!(declaration(:probe), @id, :note, @note)}
      data-p-user={Island.encode!(declaration(:probe), @id, :user, @user)}
      data-p-items={Island.encode!(declaration(:probe), @id, :items, @items)}
      data-p-open_items={Island.encode!(declaration(:probe), @id, :open_items, @open_items)}
      data-p-title={Island.encode!(declaration(:probe), @id, :title, @title)}
      data-p-tags={Island.encode!(declaration(:probe), @id, :tags, @tags)}
    >
      <div data-root></div>
    </solid-island>
    """
  end

  attr :id, :string, default: "rows"
  attr :items, :list, required: true

  def rows(assigns) do
    ~H"""
    <solid-island
      id={@id}
      phx-hook="Gizzard"
      phx-update="ignore"
      data-name="rows"
      data-schema={Island.schema(declaration(:rows))}
      data-p-items={Island.encode!(declaration(:rows), @id, :items, @items)}
    >
      <div data-root></div>
    </solid-island>
    """
  end

  attr :id, :string, default: "coded_rows"
  attr :items, :list, required: true

  def coded_rows(assigns) do
    ~H"""
    <solid-island
      id={@id}
      phx-hook="Gizzard"
      phx-update="ignore"
      data-name="coded_rows"
      data-schema={Island.schema(declaration(:coded_rows))}
      data-p-items={Island.encode!(declaration(:coded_rows), @id, :items, @items)}
    >
      <div data-root></div>
    </solid-island>
    """
  end

  attr :id, :string, default: "counter"
  attr :label, :string, required: true
  attr :count, :integer, required: true

  def counter(assigns) do
    ~H"""
    <solid-island
      id={@id}
      phx-hook="Gizzard"
      phx-update="ignore"
      data-name="counter"
      data-schema={Island.schema(declaration(:counter))}
      data-p-label={Island.encode!(declaration(:counter), @id, :label, @label)}
      data-p-count={Island.encode!(declaration(:counter), @id, :count, @count)}
    >
      <div data-root></div>
    </solid-island>
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :count, :integer, required: true

  def stale_counter(assigns) do
    ~H"""
    <solid-island
      id={@id}
      phx-hook="Gizzard"
      phx-update="ignore"
      data-name="counter"
      data-schema={Island.schema(declaration(:stale_counter))}
      data-p-label={Island.encode!(declaration(:stale_counter), @id, :label, @label)}
      data-p-count={Island.encode!(declaration(:stale_counter), @id, :count, @count)}
      data-p-step={Island.encode!(declaration(:stale_counter), @id, :step, 1)}
    >
      <div data-root></div>
    </solid-island>
    """
  end

  attr :id, :string, required: true
  attr :count, :integer, required: true
  attr :fail_at, :integer, required: true

  def boom_render(assigns) do
    ~H"""
    <solid-island
      id={@id}
      phx-hook="Gizzard"
      phx-update="ignore"
      data-name="boom_render"
      data-schema={Island.schema(declaration(:boom_render))}
      data-p-count={Island.encode!(declaration(:boom_render), @id, :count, @count)}
      data-p-fail_at={Island.encode!(declaration(:boom_render), @id, :fail_at, @fail_at)}
    >
      <div data-root></div>
    </solid-island>
    """
  end

  attr :id, :string, default: "boom_effect"
  attr :count, :integer, required: true

  def boom_effect(assigns) do
    ~H"""
    <solid-island
      id={@id}
      phx-hook="Gizzard"
      phx-update="ignore"
      data-name="boom_effect"
      data-schema={Island.schema(declaration(:boom_effect))}
      data-p-count={Island.encode!(declaration(:boom_effect), @id, :count, @count)}
    >
      <div data-root></div>
    </solid-island>
    """
  end

  attr :id, :string, default: "slow"
  attr :label, :string, required: true

  def slow(assigns) do
    ~H"""
    <solid-island
      id={@id}
      phx-hook="Gizzard"
      phx-update="ignore"
      data-name="slow"
      data-schema={Island.schema(declaration(:slow))}
      data-p-label={Island.encode!(declaration(:slow), @id, :label, @label)}
    >
      <div data-root></div>
    </solid-island>
    """
  end

  defp declaration(:probe), do: @probe
  defp declaration(:rows), do: @rows
  defp declaration(:coded_rows), do: @coded_rows
  defp declaration(:counter), do: @counter
  defp declaration(:stale_counter), do: @stale_counter
  defp declaration(:boom_render), do: @boom_render
  defp declaration(:boom_effect), do: @boom_effect
  defp declaration(:slow), do: @slow
end
