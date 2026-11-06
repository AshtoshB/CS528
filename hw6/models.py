from google.cloud import storage
from google.cloud.sql.connector import Connector
from sklearn.metrics import accuracy_score
from sklearn.model_selection import train_test_split
from sklearn.preprocessing import OneHotEncoder
from sklearn.tree import DecisionTreeClassifier
import sqlalchemy

bucket_name = "assignment2_contents"
project = "circular-beacon-508221-d7"
output_folder = "assignment6/"

instance = "circular-beacon-508221-d7:us-central1:my-sql-assignment5"
db_user = "hw5user"
db_pass = "Cs528-Requests-2026"
db_name = "assignment6"

# 20% of the rows are kept back to test each model
test_size = 0.2
seed = 1


def read_rows(query):
    connector = Connector()

    def getconn():
        return connector.connect(instance, "pymysql", user=db_user, password=db_pass, db=db_name)

    engine = sqlalchemy.create_engine("mysql+pymysql://", creator=getconn)

    with engine.connect() as conn:
        rows = conn.execute(sqlalchemy.text(query)).fetchall()

    connector.close()
    return rows


def save_output(file_name, lines):
    storage_client = storage.Client(project=project)
    bucket = storage_client.bucket(bucket_name)
    page = bucket.blob(output_folder + file_name)

    with page.open("w") as f:
        for line in lines:
            f.write(line + "\n")

    print("saved gs://" + bucket_name + "/" + output_folder + file_name)


def accuracy_line(actual, predicted):
    accuracy = accuracy_score(actual, predicted) * 100
    return "accuracy: " + str(round(accuracy, 2)) + "% on " + str(len(actual)) + " test rows"


# each ip is only in client_ips once, so no ip in the test set was seen in training
def country_model():
    rows = read_rows("SELECT client_ip, country FROM client_ips")

    ips = []
    numbers = []
    countries = []

    for row in rows:
        parts = row[0].split(".")
        ips.append(row[0])
        numbers.append([int(parts[0]), int(parts[1]), int(parts[2]), int(parts[3])])
        countries.append(row[1])

    ips_train, ips_test, x_train, x_test, y_train, y_test = train_test_split(
        ips, numbers, countries, test_size=test_size, random_state=seed)

    model = DecisionTreeClassifier(random_state=seed)
    model.fit(x_train, y_train)
    predicted = model.predict(x_test)

    # some country names have a comma in them, so the columns are split with | instead
    lines = ["client_ip | actual_country | predicted_country"]

    for i in range(len(ips_test)):
        lines.append(ips_test[i] + " | " + y_test[i] + " | " + predicted[i])

    result = accuracy_line(y_test, predicted)
    lines.append(result)
    print("country model", result)

    save_output("country_model_output.txt", lines)


# the scanners have no income so they are left out
def income_model():
    rows = read_rows("SELECT age, gender, time_of_day, income FROM requests WHERE income IS NOT NULL")

    features = []
    incomes = []

    for row in rows:
        features.append([row[0], row[1], str(row[2].hour)])
        incomes.append(row[3])

    x_train, x_test, y_train, y_test = train_test_split(
        features, incomes, test_size=test_size, random_state=seed)

    # these are categories and not amounts, so each value gets its own 0 or 1 column
    encoder = OneHotEncoder()
    encoded_train = encoder.fit_transform(x_train)
    encoded_test = encoder.transform(x_test)

    # min_samples_leaf stops the tree from memorizing single rows
    model = DecisionTreeClassifier(random_state=seed, min_samples_leaf=20)
    model.fit(encoded_train, y_train)
    predicted = model.predict(encoded_test)

    lines = ["age | gender | hour | actual_income | predicted_income"]

    for i in range(len(x_test)):
        lines.append(x_test[i][0] + " | " + x_test[i][1] + " | " + x_test[i][2] + " | " + y_test[i] + " | " + predicted[i])

    result = accuracy_line(y_test, predicted)
    lines.append(result)
    print("income model", result)

    save_output("income_model_output.txt", lines)


if __name__ == "__main__":
    country_model()
    income_model()
