#!/bin/bash
# tears down what setup.sh made so nothing keeps billing
# run it with: bash cleanup.sh

# hardcoded on purpose, so the grader's own project is never used
project=circular-beacon-508221-d7
region=us-central1
zone=us-central1-a

cluster=web-server-cluster
repo=assignment9

gcloud config set project $project


echo "--- deleting the cluster ---"
# deleting the service first releases the load balancer's ip, the cluster delete doesn't always do that
if gcloud container clusters describe $cluster --zone=$zone > /dev/null 2>&1; then
    gcloud container clusters get-credentials $cluster --zone=$zone
    kubectl delete service web-server --ignore-not-found
    gcloud container clusters delete $cluster --zone=$zone --quiet
fi


echo "--- deleting the vms ---"
# http-client is not made by setup.sh, but delete it too if it was made for testing
for vm in forbidden-reporter http-client; do
    if gcloud compute instances describe $vm --zone=$zone > /dev/null 2>&1; then
        gcloud compute instances delete $vm --zone=$zone --quiet
    fi
done


echo "--- deleting the container image ---"
if gcloud artifacts repositories describe $repo --location=$region > /dev/null 2>&1; then
    gcloud artifacts repositories delete $repo --location=$region --quiet
fi


echo "--- done ---"
