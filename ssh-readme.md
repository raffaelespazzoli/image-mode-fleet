```sh
virtctl ssh vm/payments-api-01/team-payments --username=cloud-user \
  --identity-file=/home/rspazzol/.ssh/id_rsa \
  --local-ssh-opts="-o StrictHostKeyChecking=no" \
  --local-ssh-opts="-o UserKnownHostsFile=/dev/null"
  ```