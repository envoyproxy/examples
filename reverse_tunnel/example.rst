.. _install_sandboxes_reverse_tunnel:

Reverse tunnels
===============

.. sidebar:: Requirements

   .. include:: _include/docker-env-setup-link.rst

   :ref:`curl <start_sandboxes_setup_curl>`
        Used to make HTTP requests.

   :ref:`jq <start_sandboxes_setup_jq>`
        Parse JSON output from the upstream echo server.

This sandbox demonstrates Envoy's :ref:`reverse tunnels <overview_reverse_tunnel>`.

A reverse tunnel is for when one Envoy has services behind it that another Envoy needs to reach, but cannot
connect to, for example because they are behind a firewall or NAT. The Envoy with the services connects out
to the other, and that connection is kept and used the other way round, to send requests back to it.

There are two Envoys in this example:

- the *initiator*, which has a ``service`` behind it, and opens the tunnels.
- the *responder*, which accepts the tunnels, and sends the requests it receives down them.

Nothing connects to the initiator: it publishes no port other than its admin interface.

.. warning::

   Reverse tunnels are alpha, a work in progress, and are not covered by Envoy's security policy.

Step 1: Start all of our containers
***********************************

Change to the ``reverse_tunnel`` directory, and start the containers.

.. code-block:: console

    $ pwd
    examples/reverse_tunnel
    $ docker compose pull
    $ docker compose up --build -d
    $ docker compose ps

    NAME                               IMAGE                            SERVICE           STATUS                   PORTS
    reverse_tunnel-initiator-envoy-1   reverse_tunnel-initiator-envoy   initiator-envoy   Up 5 seconds (healthy)   0.0.0.0:9902->9901/tcp
    reverse_tunnel-responder-envoy-1   reverse_tunnel-responder-envoy   responder-envoy   Up 6 seconds (healthy)   0.0.0.0:9901->9901/tcp, 0.0.0.0:10000->10000/tcp
    reverse_tunnel-service-1           reverse_tunnel-echo              service           Up 6 seconds             8080/tcp

Step 2: Check the initiator has connected its tunnels
*****************************************************

The initiator is configured with :download:`initiator-envoy.yaml </start/sandboxes/_include/reverse_tunnel/initiator-envoy.yaml>`.

Its listener has no port to listen on. Its address is instead resolved by ``envoy.resolvers.reverse_connection``,
and says who the initiator is, and which cluster to open tunnels to:

.. yamlinclude:: _include/reverse_tunnel/initiator-envoy.yaml
    :path:
       static_resources.listeners[name=reverse_conn_listener]
       address.socket_address
    :emphasize: address

That is the initiator's node, cluster and tenant, and then one connection to ``upstream-cluster``, which is the
responder. The requests that arrive through a tunnel are handled by this listener, which routes them to the
``service``.

The initiator's stats show the tunnels it has connected. They are hidden by default, and its admin interface
is on port ``9902``:

.. code-block:: console

   $ curl -s "http://localhost:9902/stats?hidden=include" | grep downstream_reverse_connection.cluster
   downstream_reverse_connection.cluster.upstream-cluster.connected: 4
   downstream_reverse_connection.cluster.upstream-cluster.connecting: 0

Each of Envoy's worker threads opens its own tunnel, so the number that you see depends on how many CPUs
you have.

Step 3: Check the responder has accepted the tunnels
****************************************************

The responder is configured with :download:`responder-envoy.yaml </start/sandboxes/_include/reverse_tunnel/responder-envoy.yaml>`.

It accepts the tunnels on port ``9000``, with the ``envoy.filters.network.reverse_tunnel`` filter, and keeps
them for a cluster of the type ``envoy.clusters.reverse_connection`` to use.

Its stats show the tunnels it has accepted, by the cluster and by the node of the initiator. Its admin
interface is on port ``9901``:

.. code-block:: console

   $ curl -s "http://localhost:9901/stats?hidden=include" | grep -E "upstream_reverse_connection.(clusters|nodes)"
   upstream_reverse_connection.clusters.downstream-cluster: 4
   upstream_reverse_connection.nodes.downstream-node: 4

Step 4: Request the service by the initiator's cluster
******************************************************

The responder listens for requests on port ``10000``, and routes them to its reverse connection cluster.

That cluster needs to know which initiator a request is for. Here, a Lua filter takes that from a header of
the request, either ``x-node-id`` or ``x-cluster-id``, and the cluster is configured to use what it finds:

.. yamlinclude:: _include/reverse_tunnel/responder-envoy.yaml
    :path:
       static_resources.clusters[name=reverse_connection_cluster]
       cluster_type
    :emphasize: typed_config.host_id_format

Make a request for the initiator's cluster, and it is answered by the ``service`` behind the initiator:

.. code-block:: console

   $ curl -s -H "x-cluster-id: downstream-cluster" http://localhost:10000/downstream_service | jq '{hostname, path}'
   {
     "hostname": "service",
     "path": "/downstream_service"
   }

Step 5: Request the service by the initiator's node
***************************************************

A cluster may have many nodes, each with their own tunnels. A request can instead be sent to one of them:

.. code-block:: console

   $ curl -s -H "x-node-id: downstream-node" http://localhost:10000/downstream_service | jq '{hostname, path}'
   {
     "hostname": "service",
     "path": "/downstream_service"
   }

.. seealso::

   :ref:`Reverse tunnels <overview_reverse_tunnel>`
      Learn more about Envoy's reverse tunnels, and how they are configured.
