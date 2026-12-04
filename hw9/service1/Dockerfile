# the web server and everything it needs, so GKE can run it anywhere
FROM python:3.12-slim

WORKDIR /app

# the same libraries startup.sh installed on the VM in assignment 4
RUN pip install google-cloud-storage google-cloud-pubsub google-cloud-logging requests

COPY main.py .

# the server listens on port 80
EXPOSE 80

# -u so the prints show up in the container's log right away
CMD ["python3", "-u", "main.py"]
