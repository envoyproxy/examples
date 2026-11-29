#!/bin/bash -e

export NAME=mysql

# shellcheck source=verify-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/../verify-common.sh"


# The client is run in the MySQL container, and connects through the proxy,
# without TLS so that Envoy can read what is sent.
_mysql () {
    "${DOCKER_COMPOSE[@]}" exec -T mysql mysql -h proxy -P 1999 -u root --ssl-mode=DISABLED "${@}"
}

wait_for 40 _mysql -e 'SHOW DATABASES;'

run_log "Create a mysql database"
_mysql -e "CREATE DATABASE test;"
_mysql -e "show databases;" | grep test

run_log "Create a mysql table"
_mysql -e "USE test; CREATE TABLE test ( text VARCHAR(255) ); INSERT INTO test VALUES ('hello, world!');"
_mysql -e "SELECT COUNT(*) from test.test;" | grep 1

run_log "Check mysql egress stats"
responds_with \
    egress_mysql \
    "http://localhost:${PORT_ADMIN}/stats?filter=egress_mysql"

run_log "Check mysql TCP stats"
responds_with \
    mysql_tcp \
    "http://localhost:${PORT_ADMIN}/stats?filter=mysql_tcp"
