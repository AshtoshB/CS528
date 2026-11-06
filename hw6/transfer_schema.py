from google.cloud.sql.connector import Connector
import sqlalchemy

instance = "circular-beacon-508221-d7:us-central1:my-sql-assignment5"
db_user = "hw5user"
db_pass = "Cs528-Requests-2026"
old_db = "assignment5"
new_db = "assignment6"

connector = Connector()


def getconn():
    return connector.connect(instance, "pymysql", user=db_user, password=db_pass)


def count_rows(conn, table):
    return conn.execute(sqlalchemy.text("SELECT COUNT(*) FROM " + table)).scalar()


if __name__ == "__main__":
    engine = sqlalchemy.create_engine("mysql+pymysql://", creator=getconn)

    with engine.connect() as conn:
        conn.execute(sqlalchemy.text("CREATE DATABASE IF NOT EXISTS " + new_db))

        # a country decides whether it is banned
        conn.execute(sqlalchemy.text(
            "CREATE TABLE IF NOT EXISTS " + new_db + ".countries ("
            "country VARCHAR(100) PRIMARY KEY, "
            "is_banned BOOLEAN)"))

        # an ip address is always in the same country
        conn.execute(sqlalchemy.text(
            "CREATE TABLE IF NOT EXISTS " + new_db + ".client_ips ("
            "client_ip VARCHAR(45) PRIMARY KEY, "
            "country VARCHAR(100), "
            "FOREIGN KEY (country) REFERENCES " + new_db + ".countries (country))"))

        # client_ip is empty for the internet scanners, they don't send the headers
        conn.execute(sqlalchemy.text(
            "CREATE TABLE IF NOT EXISTS " + new_db + ".requests ("
            "id INT AUTO_INCREMENT PRIMARY KEY, "
            "client_ip VARCHAR(45), "
            "gender VARCHAR(10), "
            "age VARCHAR(10), "
            "income VARCHAR(20), "
            "time_of_day DATETIME, "
            "requested_file VARCHAR(255), "
            "FOREIGN KEY (client_ip) REFERENCES " + new_db + ".client_ips (client_ip))"))

        # same as before, everything in it already depends only on id
        conn.execute(sqlalchemy.text(
            "CREATE TABLE IF NOT EXISTS " + new_db + ".failed_requests ("
            "id INT AUTO_INCREMENT PRIMARY KEY, "
            "request_time DATETIME, "
            "requested_file VARCHAR(255), "
            "error_code INT)"))

        # the order matters, a table has to be filled before another table can point to it
        # INSERT IGNORE skips rows that were already copied, so this is safe to run again
        conn.execute(sqlalchemy.text(
            "INSERT IGNORE INTO " + new_db + ".countries (country, is_banned) "
            "SELECT DISTINCT country, is_banned FROM " + old_db + ".requests "
            "WHERE country IS NOT NULL"))

        conn.execute(sqlalchemy.text(
            "INSERT IGNORE INTO " + new_db + ".client_ips (client_ip, country) "
            "SELECT DISTINCT client_ip, country FROM " + old_db + ".requests "
            "WHERE client_ip IS NOT NULL"))

        conn.execute(sqlalchemy.text(
            "INSERT IGNORE INTO " + new_db + ".requests "
            "(id, client_ip, gender, age, income, time_of_day, requested_file) "
            "SELECT id, client_ip, gender, age, income, time_of_day, requested_file "
            "FROM " + old_db + ".requests"))

        conn.execute(sqlalchemy.text(
            "INSERT IGNORE INTO " + new_db + ".failed_requests "
            "(id, request_time, requested_file, error_code) "
            "SELECT id, request_time, requested_file, error_code "
            "FROM " + old_db + ".failed_requests"))

        conn.commit()

        # print the schema so it can be checked
        for table in ["countries", "client_ips", "requests", "failed_requests"]:
            print("table:", table, "rows:", count_rows(conn, new_db + "." + table))

            columns = conn.execute(sqlalchemy.text("DESCRIBE " + new_db + "." + table))

            for column in columns:
                print("   ", column[0], column[1], column[3])

        print("rows in the old requests table:", count_rows(conn, old_db + ".requests"))
        print("rows in the old failed_requests table:", count_rows(conn, old_db + ".failed_requests"))

        # put the old rows back together from the new tables, nothing should be different
        different = conn.execute(sqlalchemy.text(
            "SELECT COUNT(*) FROM " + old_db + ".requests o "
            "JOIN " + new_db + ".requests r ON o.id = r.id "
            "LEFT JOIN " + new_db + ".client_ips i ON r.client_ip = i.client_ip "
            "LEFT JOIN " + new_db + ".countries c ON i.country = c.country "
            "WHERE o.country IS NOT NULL AND "
            "(o.client_ip != r.client_ip OR o.country != c.country OR o.is_banned != c.is_banned)")).scalar()

        print("rows that don't match the old table:", different)

    connector.close()
