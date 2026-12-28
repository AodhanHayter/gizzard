# `mix test --only install` generates an application, with the network, and needs ports 4000 and 5173.
ExUnit.start(exclude: [:install])
