"""LocalDockerCloudInstance: a FogROS2 CloudInstance backed by a local container.

Replication helper (not part of upstream). It replaces the cloud-provider
specific part of AWSCloudInstance (create security group / key pair / EC2 VM)
by an already running local "cloud" container reachable over SSH. Everything
else is the unmodified upstream CloudInstance code path:
  connect() (paramiko/SCP) -> push_ros_workspace() (tar + scp + extract)
  -> push_to_cloud_nodes() (pickled CloudNodes) -> push_and_setup_vpn()
  (WireGuard) -> configure_DDS() (CycloneDDS over wg0) -> launch_cloud_node()
  (remote colcon build + ros2 launch fogros2 cloud.launch.py).
No cloud account or cloud API is used.
"""
import os
import socket

from fogros2.cloud_instance import CloudInstance


class LocalDockerCloudInstance(CloudInstance):
    def __init__(self, host="fogros2-cloud", ssh_key_path=None,
                 username="ubuntu", **kwargs):
        super().__init__(**kwargs)
        self.cloud_service_provider = "LOCAL_DOCKER"
        self._username = username
        self._ip = socket.gethostbyname(host)
        self._ssh_key_path = ssh_key_path or os.environ.get(
            "FOGROS2_LOCAL_SSH_KEY", "/keys/id_rsa")
        self.create()

    def create(self):
        self.logger.info(
            f"Using local 'cloud' container {self._ip} as instance {self._name}")
        self.info(flush_to_disk=True)
        self.connect()
        self.push_ros_workspace()
        self.info(flush_to_disk=True)
        self._is_created = True
