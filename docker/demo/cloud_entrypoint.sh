#!/bin/bash
# "Cloud" side: plays the role of the EC2 VM created by AWSCloudInstance.
# Creates an SSH key pair (PEM RSA, as AWS create_key_pair returns), authorizes
# it for user 'ubuntu', publishes the private key on the shared /keys volume
# and runs sshd in the foreground.
set -e
mkdir -p /keys /home/ubuntu/.ssh
if [ ! -f /keys/id_rsa ]; then
  ssh-keygen -q -t rsa -b 3072 -m PEM -N "" -f /keys/id_rsa.tmp
  mv /keys/id_rsa.tmp.pub /keys/id_rsa.pub; mv /keys/id_rsa.tmp /keys/id_rsa
fi
cp /keys/id_rsa.pub /home/ubuntu/.ssh/authorized_keys
chown -R ubuntu:ubuntu /home/ubuntu/.ssh; chmod 700 /home/ubuntu/.ssh; chmod 600 /home/ubuntu/.ssh/authorized_keys
chmod 644 /keys/id_rsa
# environment for the remote non-interactive shell (ROS_DISTRO is read by FogROS2 locally)
mkdir -p /run/sshd
echo "[cloud] sshd starting on $(hostname -i)"
exec /usr/sbin/sshd -D -e
