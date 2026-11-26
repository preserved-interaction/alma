#!/bin/bash

# WebKit needs 3-4 GiB of RAM per build job, so the default pins cmake to 16 CPUs.
taskset -c "${ALMA_BUILD_CPUS:-0-15}" cmake "$@"
