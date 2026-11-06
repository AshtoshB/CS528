#!/bin/bash
# starts the database, runs the 2 models on a new VM, then stops the database and deletes the VM
# run it with: bash run.sh
# assumes the bucket from assignment 2 (assignment2_contents) already exists, and
# the database from assignment 5 was already transferred with transfer_schema.py

# hardcoded on purpose, so the grader's own project is never used
project=circular-beacon-508221-d7
zone=us-central1-a
bucket=assignment2_contents
instance=my-sql-assignment5
vm=models-vm

models_sa=assignment6-models@$project.iam.gserviceaccount.com

# work from the folder this script is in, so the file paths below always work
cd "$(dirname "$0")"

gcloud config set project $project


echo "--- turning on the apis ---"
gcloud services enable compute.googleapis.com sqladmin.googleapis.com


echo "--- service account ---"
if ! gcloud iam service-accounts describe $models_sa > /dev/null 2>&1; then
    gcloud iam service-accounts create assignment6-models --display-name="Assignment 6 models"

    # a new account can take a moment before it can be given roles
    sleep 30
fi

# cloud sql client is only for reading rows, object admin is to write the output files
# (adding a role that is already there does nothing, so these are safe to run again)
gcloud projects add-iam-policy-binding $project --member="serviceAccount:$models_sa" --role="roles/cloudsql.client" > /dev/null
gcloud storage buckets add-iam-policy-binding gs://$bucket --member="serviceAccount:$models_sa" --role="roles/storage.objectAdmin" > /dev/null


echo "--- removing the output of the last run ---"
if gcloud storage ls gs://$bucket/assignment6/ > /dev/null 2>&1; then
    gcloud storage rm --recursive gs://$bucket/assignment6/
fi


echo "--- starting the database ---"
gcloud sql instances patch $instance --activation-policy=ALWAYS --quiet


echo "--- creating the vm ---"
# a vm could be left over if an earlier run was cancelled
if gcloud compute instances describe $vm --zone=$zone > /dev/null 2>&1; then
    gcloud compute instances delete $vm --zone=$zone --quiet
fi

gcloud compute instances create $vm --zone=$zone --machine-type=e2-medium \
    --service-account=$models_sa --scopes=cloud-platform \
    --metadata-from-file=startup-script=startup.sh,code=models.py


echo "--- waiting for the models to finish ---"
# checks once a minute and gives up after 30 minutes, so the database is never left running
waited=0
finished=no

while [ $waited -lt 30 ]; do
    if gcloud storage ls gs://$bucket/assignment6/run_log.txt > /dev/null 2>&1; then
        finished=yes
        break
    fi

    echo "still running, $waited minutes so far"
    sleep 60
    waited=$((waited + 1))
done


echo "--- stopping the database ---"
gcloud sql instances patch $instance --activation-policy=NEVER --quiet


echo "--- deleting the vm ---"
gcloud compute instances delete $vm --zone=$zone --quiet


if [ $finished = no ]; then
    echo "the models did not finish in 30 minutes"
    exit 1
fi


echo "--- country model output (gs://$bucket/assignment6/country_model_output.txt) ---"
gcloud storage cat gs://$bucket/assignment6/country_model_output.txt

echo "--- income model output (gs://$bucket/assignment6/income_model_output.txt) ---"
gcloud storage cat gs://$bucket/assignment6/income_model_output.txt

echo "--- program log (gs://$bucket/assignment6/run_log.txt) ---"
gcloud storage cat gs://$bucket/assignment6/run_log.txt

echo "--- done ---"
