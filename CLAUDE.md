# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

FogROS2 (ICRA 2023, "FogROS2: An Adaptive Platform for Cloud and Fog Robotics Using ROS 2") extends the ROS 2 launch system so that selected nodes of a launch file run on a cloud machine (AWS EC2, GCP Compute Engine, or a Kubernetes pod) while the rest run on the robot. It provisions the machine, pushes the colcon workspace, sets up a WireGuard VPN between robot and cloud, configures CycloneDDS over the VPN and launches the cloud nodes remotely. Pure Python (ament_python), branch `humble`.

## Layout

- `fogros2/` (ROS package `fogros2`)
  - `fogros2/launch_description.py` – `FogROSLaunchDescription`: filters `CloudNode`s out of the local launch, pickles them to `/tmp/to_cloud_<machine>`, generates VPN configs, starts the robot VPN, then per machine: `push_to_cloud_nodes` → `push_and_setup_vpn` → `configure_DDS` → `launch_cloud_dockers` → `launch_cloud_node` (thread). Also adds image_transport republish nodes for `stream_topics`.
  - `fogros2/cloud_node.py` – `CloudNode(launch_ros Node)` with a `machine`; pickling drops the machine.
  - `fogros2/cloud_instance.py` – abstract `CloudInstance`: SSH/SCP (`scp.py`, paramiko), workspace tar push (`util.make_zip_file`), apt/pip installs, WireGuard setup, CycloneDDS config (`dds_config_builder.py`), remote `colcon build` + `ros2 launch fogros2 cloud.launch.py`. Needs `RMW_IMPLEMENTATION` and `CYCLONEDDS_URI` set. Remote user `ubuntu`, colcon expected at `~/.local/bin/colcon`.
  - `fogros2/aws_cloud_instance.py` (boto3: security group, key pair, EC2), `gcp_cloud_instance.py`, `kubernetes/generic.py` – providers; each implements `create()`.
  - `fogros2/vpn.py`, `wgconfig.py`, `wgexec.py` – WireGuard key/config generation (robot 10.0.0.1, cloud 10.0.0.2, port 51820), `sudo wg-quick up wg0`.
  - `launch/cloud.launch.py` – run on the cloud: unpickles `/tmp/to_cloud_nodes` and launches them.
  - `fogros2/verb/` – `ros2 fog list|delete|connect|image` CLI (reads `~/.fogros2/instances/*/info`).
  - `utils/` – AWS region/AMI and cheapest-instance selection (`talker.auto_aws.launch.py`).
  - `configs/cyclonedds.ubuntu.{2004,2204}.xml` – robot-side CycloneDDS config (interface wg0, peers 10.0.0.1/2).
- `fogros2_examples/` – talker/listener nodes and launch files `talker.{local,aws,auto_aws,gcp,kube}.launch.py`.
- `Dockerfile`, `ros_entrypoint.sh` – upstream image (Ubuntu 22.04 + ROS 2 Humble desktop + CycloneDDS + WireGuard + AWS CLI v2).

## Build / test

```bash
source /opt/ros/humble/setup.bash
colcon build && source install/setup.bash
colcon test && colcon test-result --all      # only lint tests (flake8, pep257, copyright)
export RMW_IMPLEMENTATION=rmw_cyclonedds_cpp
export CYCLONEDDS_URI=file://$(pwd)/install/fogros2/share/fogros2/configs/cyclonedds.ubuntu.2204.xml
ros2 launch fogros2_examples talker.local.launch.py   # all local
ros2 launch fogros2_examples talker.aws.launch.py     # needs AWS credentials (~/.aws) - creates EC2 resources!
```

## Docker (replication)

Files added for the replication (upstream files untouched):

- `docker/Dockerfile.demo` – layered on the upstream image (`osrr/berkeleyautomation__fogros2:upstream`); adds openssh-server, sudo, an `ubuntu` user, userspace `wireguard-go` (wg-quick fallback if the host has no wireguard kernel module; otherwise the host kernel module is used and gets auto-loaded).
- `docker/demo/local_cloud_instance.py` – `LocalDockerCloudInstance(CloudInstance)`: replaces the provider-specific `create()` (EC2 / key pair) by an existing local container reachable via SSH; the rest of the upstream pipeline is unchanged.
- `docker/demo/talker.local_cloud.launch.py` – `talker.aws.launch.py` with that instance.
- `docker/demo/cloud_entrypoint.sh` (cloud: SSH key + sshd), `docker/demo/robot_demo.sh` (robot: colcon test, launch, checks the listener heard the cloud talker, prints `[demo] RESULT: PASS|FAIL`).
- `docker/run_demo.sh` – host orchestration: private docker network + key volume, cloud and robot containers (`--cap-add=NET_ADMIN --device /dev/net/tun`).

```bash
docker build --progress=plain -t osrr/berkeleyautomation__fogros2:upstream .
docker build --progress=plain -f docker/Dockerfile.demo -t osrr/berkeleyautomation__fogros2:demo .
ROS_DOMAIN_ID=105 docker/run_demo.sh
```

Never use real cloud credentials in this setup; the AWS/GCP/Kube paths are not exercised.
