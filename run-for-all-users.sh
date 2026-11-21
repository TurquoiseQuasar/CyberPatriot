#!/usr/bin/env bash
users = ([users])
for user in "${users[@]}"; do
    sudo chage -M 90 -m 1 -W 7 "$user"        # replace with your command
done
