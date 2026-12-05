"""talker.aws.launch.py with AWSCloudInstance replaced by a local container.

Talker runs on the "cloud" container (pushed + launched by FogROS2 over SSH),
listener runs locally on the "robot"; they talk over the FogROS2 WireGuard VPN.
"""
import os
import sys

from launch_ros.actions import Node

import fogros2

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from local_cloud_instance import LocalDockerCloudInstance  # noqa: E402


def generate_launch_description():
    ld = fogros2.FogROSLaunchDescription()
    machine1 = LocalDockerCloudInstance(
        host=os.environ.get("FOGROS2_CLOUD_HOST", "fogros2-cloud"))

    listener_node = Node(
        package="fogros2_examples", executable="listener", output="screen"
    )
    talker_node = fogros2.CloudNode(
        package="fogros2_examples",
        executable="talker",
        output="screen",
        machine=machine1,
    )
    ld.add_action(talker_node)
    ld.add_action(listener_node)
    return ld
