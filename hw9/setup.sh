#!/bin/bash
# builds the web server container, starts it on GKE and starts the forbidden country reporter on a VM
# run it with: bash setup.sh
# assumes the bucket from assignment 2 (assignment2_contents) already exists

# hardcoded on purpose, so the grader's own project is never used
project=circular-beacon-508221-d7
region=us-central1
zone=us-central1-a
bucket=assignment2_contents

cluster=web-server-cluster
repo=assignment9
image=$region-docker.pkg.dev/$project/$repo/web-server

server_sa=assignment9-server@$project.iam.gserviceaccount.com
reporter_sa=assignment9-reporter@$project.iam.gserviceaccount.com

# work from the folder this script is in, so the file paths below always work
cd "$(dirname "$0")"

gcloud config set project $project


echo "--- turning on the apis ---"
gcloud services enable compute.googleapis.com container.googleapis.com artifactregistry.googleapis.com \
    cloudbuild.googleapis.com pubsub.googleapis.com logging.googleapis.com


echo "--- service accounts ---"
make_account() {
    if ! gcloud iam service-accounts describe $1@$project.iam.gserviceaccount.com > /dev/null 2>&1; then
        gcloud iam service-accounts create $1 --display-name="$2"
    fi
}

make_account assignment9-server "Assignment 9 web server"
make_account assignment9-reporter "Assignment 9 forbidden country reporter"

# the web server reads the bucket, publishes to the topic and writes to cloud logging
# (adding a role that is already there does nothing, so these are safe to run again)
gcloud storage buckets add-iam-policy-binding gs://$bucket --member="serviceAccount:$server_sa" --role="roles/storage.objectViewer" > /dev/null
gcloud projects add-iam-policy-binding $project --member="serviceAccount:$server_sa" --role="roles/logging.logWriter" > /dev/null


echo "--- pub-sub for the forbidden country reports ---"
if ! gcloud pubsub topics describe forbidden-requests > /dev/null 2>&1; then
    gcloud pubsub topics create forbidden-requests
fi

if ! gcloud pubsub subscriptions describe forbidden-requests-local > /dev/null 2>&1; then
    gcloud pubsub subscriptions create forbidden-requests-local --topic=forbidden-requests
fi

gcloud pubsub topics add-iam-policy-binding forbidden-requests --member="serviceAccount:$server_sa" --role="roles/pubsub.publisher" > /dev/null
gcloud pubsub subscriptions add-iam-policy-binding forbidden-requests-local --member="serviceAccount:$reporter_sa" --role="roles/pubsub.subscriber" > /dev/null


echo "--- building the container ---"
# the image is kept in artifact registry so the cluster can pull it
if ! gcloud artifacts repositories describe $repo --location=$region > /dev/null 2>&1; then
    gcloud artifacts repositories create $repo --location=$region --repository-format=docker
fi

# cloud build builds the image from service1/Dockerfile, so docker doesn't have to be installed here
gcloud builds submit service1 --tag=$image


echo "--- the cluster ---"
# one small node is enough for this, the workload pool is what lets the pods use a google service account
if ! gcloud container clusters describe $cluster --zone=$zone > /dev/null 2>&1; then
    gcloud container clusters create $cluster --zone=$zone --num-nodes=1 --machine-type=e2-medium \
        --workload-pool=$project.svc.id.goog
fi

# this points kubectl at the cluster
gcloud container clusters get-credentials $cluster --zone=$zone


echo "--- the identity the web server runs as ---"
# kubernetes has its own service accounts, so a kubernetes one is made and tied to
# the google one, then whatever runs as the kubernetes one can act as the google one
if ! kubectl get serviceaccount web-server > /dev/null 2>&1; then
    kubectl create serviceaccount web-server
fi

gcloud iam service-accounts add-iam-policy-binding $server_sa --role="roles/iam.workloadIdentityUser" \
    --member="serviceAccount:$project.svc.id.goog[default/web-server]" > /dev/null

kubectl annotate serviceaccount web-server iam.gke.io/gcp-service-account=$server_sa --overwrite


echo "--- the deployment ---"
if ! kubectl get deployment web-server > /dev/null 2>&1; then
    kubectl create deployment web-server --image=$image
else
    # the image was just rebuilt, so make the pods pick it up
    kubectl rollout restart deployment web-server
fi

# a new deployment runs as the default kubernetes account, which has no google identity,
# this switches it to the one made above without editing any yaml by hand
kubectl set serviceaccount deployment web-server web-server

# a load balancer gives the deployment an ip the internet can reach on port 80
if ! kubectl get service web-server > /dev/null 2>&1; then
    kubectl expose deployment web-server --type=LoadBalancer --port=80 --target-port=80
fi


echo "--- the forbidden country reporter vm ---"
# same as assignment 4, startup.sh installs everything and starts the program
if ! gcloud compute instances describe forbidden-reporter --zone=$zone > /dev/null 2>&1; then
    gcloud compute instances create forbidden-reporter --zone=$zone --machine-type=f1-micro \
        --service-account=$reporter_sa --scopes=cloud-platform \
        --metadata-from-file=startup-script=startup.sh,code=service2/main.py
fi


echo "--- waiting for the web server's ip ---"
server_ip=""

while [ "$server_ip" = "" ]; do
    sleep 10
    server_ip=$(kubectl get service web-server -o jsonpath="{.status.loadBalancer.ingress[0].ip}")
done

kubectl rollout status deployment web-server

echo "--- done ---"
echo "web server: http://$server_ip/"
kubectl get pods
