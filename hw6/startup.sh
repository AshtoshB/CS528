#!/bin/bash
# runs when the VM boots, as root

apt-get update
apt-get install -y python3-venv

python3 -m venv /opt/venv

# pymysql 1.2 has a bug logging in to MySQL 8.4, so use the version before it
/opt/venv/bin/pip install google-cloud-storage sqlalchemy "cloud-sql-python-connector[pymysql]" "pymysql<1.2" scikit-learn

# the python code is passed in as metadata called "code" when the VM is created
curl -s -H "Metadata-Flavor: Google" http://metadata.google.internal/computeMetadata/v1/instance/attributes/code > /opt/main.py

/opt/venv/bin/python3 -u /opt/main.py > /var/log/app.log 2>&1

# run.sh waits for this file, it gets uploaded even if the program failed so run.sh doesn't wait forever
gcloud storage cp /var/log/app.log gs://assignment2_contents/assignment6/run_log.txt
