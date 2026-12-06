---
venue: ICRA
year: 2023
repo: BerkeleyAutomation__FogROS2
url: https://github.com/BerkeleyAutomation/FogROS2
commit: f32b6af
paper: "FogROS2: An Adaptive Platform for Cloud and Fog Robotics Using ROS 2"
languages: Python
ros: ROS 2 Humble
upstream_docker: Dockerfile works (Ubuntu 22.04 + Humble desktop + CycloneDDS + WireGuard + AWS CLI; builds as-is)
replication_files: CLAUDE.md, docker/Dockerfile.demo, docker/run_demo.sh, docker/demo/local_cloud_instance.py, docker/demo/talker.local_cloud.launch.py, docker/demo/cloud_entrypoint.sh, docker/demo/robot_demo.sh
base_image: ubuntu:jammy (upstream) -> osrr/berkeleyautomation__fogros2:upstream (demo layer; golang:1.22-bookworm builder for wireguard-go)
gpu_required: "no"
data: none
demo: "talker.aws.launch.py with AWSCloudInstance replaced by a local SSH container: FogROS2 pushes the workspace over SCP, sets up WireGuard + CycloneDDS, launches the talker remotely; robot listener must hear it over the VPN"
run_command: docker build -t osrr/berkeleyautomation__fogros2:upstream . && docker build -f docker/Dockerfile.demo -t osrr/berkeleyautomation__fogros2:demo . && ROS_DOMAIN_ID=105 docker/run_demo.sh
result: partial
result_detail: "Local fog pipeline works end-to-end (SSH/SCP workspace push, WireGuard wg0 10.0.0.1<->10.0.0.2, remote colcon build + pickled CloudNode launch); robot listener received 107 msgs from cloud talker in 60 s, RESULT: PASS; colcon test 5/6 (flake8 E501 in cloud_instance.py); AWS/GCP/Kube provisioning and paper benchmarks not run (no cloud account)"
fixes: none needed for upstream Dockerfile; added LocalDockerCloudInstance (CloudInstance subclass, create() = SSH to existing container) since no local provider exists; cloud container with sshd + ubuntu user + passwordless sudo + ~/.local/bin/colcon symlink; sudo installed on robot; timeout -k needed because the SSH thread keeps ros2 launch alive after SIGINT
image_size: 4.7 GB (upstream), 4.71 GB (demo)
build_minutes: 10
work_minutes: 30
date: "2026-12-05"
---

## Summary

FogROS2 extends the ROS 2 launch system so that `fogros2.CloudNode`s in a `FogROSLaunchDescription` are run on a cloud machine (AWS EC2 / GCP / Kubernetes) while the rest runs on the robot, connected through an automatically configured WireGuard VPN and CycloneDDS. No cloud account is available, so the cloud provider was replaced by a local "cloud" container reachable over SSH (a 40-line `CloudInstance` subclass that only replaces the provider-specific `create()`); everything else is the unmodified upstream code path. The upstream Dockerfile builds as-is. The two-container demo (robot + cloud on a private Docker network) runs the FogROS2 talker example: the talker is deployed to the "cloud" container and the robot's listener receives its messages over the WireGuard tunnel. Result **partial**: the local fog plumbing is verified end-to-end, but the actual cloud providers (EC2/GCP/Kube provisioning, AMI selection) and the paper's cloud latency/cost experiments cannot be run here.

## Repository

- `fogros2/` – the package: `launch_description.py` (FogROSLaunchDescription: pickles CloudNodes, VPN, per-machine push/launch), `cloud_instance.py` (abstract base: paramiko SSH/SCP, workspace tar push, WireGuard, CycloneDDS config, remote `colcon build` + `ros2 launch fogros2 cloud.launch.py`), `aws_cloud_instance.py`, `gcp_cloud_instance.py`, `kubernetes/generic.py`, `vpn.py`/`wgconfig.py`/`wgexec.py`, `ros2 fog` CLI verbs, `utils/` (region/AMI/instance-type selection).
- `fogros2_examples/` – talker/listener and `talker.{local,aws,auto_aws,gcp,kube}.launch.py`.
- `Dockerfile`, `ros_entrypoint.sh` – upstream image (sets RMW=cyclonedds and CYCLONEDDS_URI to the wg0 config).
- Tests: only ament lint tests (flake8, pep257, copyright).

## Steps

1. Read README, Dockerfile, launch files and the CloudInstance / launch-description code. No local or "docker" provider exists; all providers create real cloud resources (`talker.local.launch.py` runs everything locally without FogROS2 machinery).
2. Built the upstream Dockerfile untouched (`osrr/berkeleyautomation__fogros2:upstream`, ~9 min, mostly `ros-humble-desktop`). Build OK; `import fogros2` and `talker.local.launch.py` run.
3. Wrote `docker/demo/local_cloud_instance.py`: `LocalDockerCloudInstance(CloudInstance)` resolves a container hostname, uses an SSH key from a shared volume, and in `create()` calls the upstream `info()`, `connect()`, `push_ros_workspace()` (instead of creating a security group, key pair and EC2 instance). `docker/demo/talker.local_cloud.launch.py` is `talker.aws.launch.py` with this instance.
4. `docker/Dockerfile.demo` (on top of the upstream image): openssh-server, sudo (FogROS2 calls `sudo wg-quick` locally), user `ubuntu` with NOPASSWD sudo and `~/.local/bin/colcon` (path hard-coded in `launch_cloud_node`), wireguard-go built in a golang stage (wg-quick fallback when the host has no WireGuard module). `cloud_entrypoint.sh` creates a PEM RSA key (like AWS `create_key_pair`), authorizes it and runs sshd; `robot_demo.sh` runs `colcon test`, then the launch with a timeout, and counts listener messages. `docker/run_demo.sh` orchestrates network, key volume and both containers (`--cap-add=NET_ADMIN --device /dev/net/tun`, `ROS_DOMAIN_ID=105`).
5. Demo build failed once: `E: Unable to locate package python3-lsb-release` (not a jammy package; removed).
6. First run: the full pipeline worked (227 messages heard) but `ros2 launch` never exited after SIGINT: the non-daemon thread running the remote `ros2 launch` over SSH keeps the process alive. Fixed with `timeout -k 10 -s INT`.
7. I had added an `ip` wrapper to force wireguard-go, but `wg-quick` prepends `/usr/bin` to PATH, so it was bypassed: `ip link add wg0 type wireguard` from a NET_ADMIN container made the host kernel auto-load the stock `wireguard` module (now loaded on the host, refcount 0, unused after the demo). Wrapper removed; the demo now uses the host kernel WireGuard (wireguard-go stays in the image as wg-quick's own fallback for hosts without the module, untested here because the module is now loaded).
8. Second run: PASS, self-terminating in ~75 s.

## Result

```
[demo] === colcon test (upstream lint tests) ===
build/fogros2/pytest.xml: 3 tests, 0 errors, 1 failure, 0 skipped
- fogros2.test.test_flake8 test_flake8   (./fogros2/cloud_instance.py:250:100: E501 line too long (117 > 99 characters))
build/fogros2_examples/pytest.xml: 3 tests, 0 errors, 0 failures, 0 skipped
Summary: 6 tests, 0 errors, 1 failure, 0 skipped
[demo] === ros2 launch talker.local_cloud.launch.py (timeout 60s) ===
[INFO] [fogros2.cloud_instance]: Using local 'cloud' container 172.18.0.2 as instance balanced-beech
[INFO] [fogros2.scp]: SCP connected!
removing old workspace
successfully extracted new workspace
balanced-beech: to be dumped
[#] ip link add wg0 type wireguard
[#] ip -4 address add 10.0.0.1/24 dev wg0          (robot)
[#] ip -4 address add 10.0.0.2/24 dev wg0          (cloud, via SSH)
[INFO] [fogros2.cloud_instance]: source /opt/ros/humble/setup.bash && cd /home/ubuntu/fog_ws && /home/ubuntu/.local/bin/colcon build --cmake-clean-cache && ... ros2 launch fogros2 cloud.launch.py
Summary: 2 packages finished [1.15s]
action added
[INFO] [talker-1]: process started with pid [111]
[talker-1] talker: selected interface "wg0" is not multicast-capable: disabling multicast
[listener-1] [WARN] [minimal_subscriber]: I am fogros2-robot (172.18.0.3). I heard: "Hello World from fogros2-cloud (172.18.0.2): 6"
[listener-1] [WARN] [minimal_subscriber]: I am fogros2-robot (172.18.0.3). I heard: "Hello World from fogros2-cloud (172.18.0.2): 7"
...
[demo]   peer: ...  endpoint: 172.18.0.2:51820  allowed ips: 10.0.0.2/32
[demo]     transfer: 97.79 KiB received, 78.60 KiB sent
[demo] listener (robot) received 107 messages from the talker on the cloud container
[demo] RESULT: PASS
```

Build logs and run outputs: `/data/ecervera/replication_scratch/BerkeleyAutomation__FogROS2/` (`build_upstream.log`, `build_demo.log`, `run1.log`, `run2.log`).

## How to reproduce

```bash
git clone -b osrr-replication https://github.com/OpenSourceRoboticsRepos/BerkeleyAutomation__FogROS2.git
cd BerkeleyAutomation__FogROS2
docker build --progress=plain -t osrr/berkeleyautomation__fogros2:upstream .
docker build --progress=plain -f docker/Dockerfile.demo -t osrr/berkeleyautomation__fogros2:demo .
ROS_DOMAIN_ID=105 docker/run_demo.sh            # DEMO_TIMEOUT=60 RUN_TESTS=0 optional
```

## Limitations / notes

- Not exercised (need a cloud account, never used): `AWSCloudInstance` (security group, key pair, EC2 creation, `install_ros`/`install_cloud_dependencies` over SSH), GCP, Kubernetes, `talker.auto_aws` region/instance selection, `ros2 fog list/delete/connect`, Foxglove/rosbridge, and the paper's cloud experiments (latency/cost of offloading SLAM, grasp planning, motion planning). The image-transport (`stream_topics`) path was not tested.
- The "cloud" is a container on the same host, so this verifies the FogROS2 deployment pipeline (SCP push, pickled CloudNode launch, WireGuard VPN, CycloneDDS over wg0), not cloud performance.
- Host side effect: the stock `wireguard` kernel module was auto-loaded on the host by the first run (unused afterwards; `sudo modprobe -r wireguard` removes it). The demo needs either that module or wireguard-go + /dev/net/tun.
- Upstream lint: one flake8 E501 failure in `fogros2/cloud_instance.py`.
- The `docker/` folder existed when the upstream image was built, so it is also copied into the upstream image's `src/` (ignored by colcon).
