#!/bin/bash

cmake --preset flatpak-webkit-release && \
    cmake --build --preset flatpak-webkit-release && \
    flatpak install --user install/flatpak-webkit-release/alma.flatpak -y && \
    flatpak run io.github.preserved_interaction.Alma