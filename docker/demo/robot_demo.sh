#!/bin/bash
# "Robot" side of the FogROS2 local-cloud demo (runs in the robot container,
# after /ros_entrypoint.sh sourced ROS + workspace and set RMW/CYCLONEDDS_URI).
#  1. upstream unit tests (colcon test: flake8 / pep257 / copyright)
#  2. ros2 launch talker.local_cloud.launch.py: FogROS2 pushes the workspace to
#     the cloud container over SSH, sets up WireGuard, launches the talker there;
#     the local listener must receive the messages over the VPN.
set -u
DEMO_TIMEOUT=${DEMO_TIMEOUT:-180}
MIN_MSGS=${MIN_MSGS:-5}
LOG=/tmp/fogros2_demo.log

echo "[demo] ROS_DISTRO=$ROS_DISTRO RMW=$RMW_IMPLEMENTATION ROS_DOMAIN_ID=${ROS_DOMAIN_ID:-0}"
echo "[demo] CYCLONEDDS_URI=$CYCLONEDDS_URI"

if [ "${RUN_TESTS:-1}" = "1" ]; then
  echo "[demo] === colcon test (upstream lint tests) ==="
  ( cd "$ROS_WS" && colcon test --event-handlers console_direct- >/tmp/colcon_test.log 2>&1;
    colcon test-result --all --verbose 2>&1 | tail -40 )
fi

echo "[demo] waiting for cloud SSH key..."
for i in $(seq 60); do [ -s /keys/id_rsa ] && break; sleep 1; done
cp /keys/id_rsa /tmp/cloud_key.pem && chmod 600 /tmp/cloud_key.pem
export FOGROS2_LOCAL_SSH_KEY=/tmp/cloud_key.pem

echo "[demo] === ros2 launch talker.local_cloud.launch.py (timeout ${DEMO_TIMEOUT}s) ==="
timeout -k 10 -s INT "$DEMO_TIMEOUT" ros2 launch /opt/fogros2_demo/talker.local_cloud.launch.py 2>&1 | tee "$LOG"

echo "[demo] === robot wg0 ==="
wg show wg0 2>&1 | sed 's/^/[demo]   /' | grep -v 'private key' || true
n=$(grep -c "\[listener-1\].*I heard" "$LOG")
first=$(grep -m1 "\[listener-1\].*I heard" "$LOG")
echo "[demo] listener (robot) received $n messages from the talker on the cloud container"
echo "[demo] first: $first"
if [ "$n" -ge "$MIN_MSGS" ]; then echo "[demo] RESULT: PASS"; exit 0; else echo "[demo] RESULT: FAIL"; exit 1; fi
