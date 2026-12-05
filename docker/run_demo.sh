#!/bin/bash
# Host-side orchestration of the FogROS2 local-cloud demo.
# Starts a "cloud" container (sshd) and a "robot" container (FogROS2 launch)
# on a private docker network, prints the robot output, cleans up.
set -u
IMG=${IMG:-osrr/berkeleyautomation__fogros2:demo}
DOMAIN=${ROS_DOMAIN_ID:-105}
NET=osrr_fogros2_net
VOL=osrr_fogros2_keys
cleanup() {
  docker rm -f osrr_fogros2_cloud >/dev/null 2>&1
  docker network rm $NET >/dev/null 2>&1
  docker volume rm $VOL >/dev/null 2>&1
}
trap cleanup EXIT
cleanup
docker network create $NET >/dev/null
docker volume create $VOL >/dev/null
docker run -d --rm --name osrr_fogros2_cloud --hostname fogros2-cloud \
  --network $NET --network-alias fogros2-cloud \
  --cap-add=NET_ADMIN --device /dev/net/tun -v $VOL:/keys \
  -e ROS_DOMAIN_ID=$DOMAIN \
  --entrypoint /opt/fogros2_demo/cloud_entrypoint.sh "$IMG" >/dev/null
docker run --rm --name osrr_fogros2_robot --hostname fogros2-robot \
  --network $NET --cap-add=NET_ADMIN --device /dev/net/tun -v $VOL:/keys \
  -e ROS_DOMAIN_ID=$DOMAIN -e DEMO_TIMEOUT=${DEMO_TIMEOUT:-180} -e RUN_TESTS=${RUN_TESTS:-1} \
  "$IMG" "$@"
rc=$?
echo "[host] cloud container log (tail):"; docker logs osrr_fogros2_cloud 2>&1 | tail -5
exit $rc
