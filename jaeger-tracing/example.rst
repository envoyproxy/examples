.. _install_sandboxes_jaeger_tracing:

Jaeger tracing
==============

.. sidebar:: Requirements

   .. include:: _include/docker-env-setup-link.rst

   :ref:`curl <start_sandboxes_setup_curl>`
        Used to make HTTP requests.

   :ref:`jq <start_sandboxes_setup_jq>`
        Parse JSON output from the Jaeger API.

The Jaeger tracing sandbox demonstrates Envoy's :ref:`request tracing <arch_overview_tracing>`
capabilities using `Jaeger <https://jaegertracing.io/>`_ as the tracing provider. This sandbox
is very similar to the front proxy architecture described above, with one difference:
service1 makes an API call to service2 before returning a response.

The three containers will be deployed inside a virtual Docker network.

All incoming requests are routed via the front Envoy, which is acting as a reverse proxy
sitting on the edge of the Docker network. Port ``10000`` is exposed
by docker compose (see :download:`docker-compose.yaml <_include/jaeger-tracing/docker-compose.yaml>`). Notice that
all Envoys are configured to collect request traces (e.g., http_connection_manager/config/tracing setup in
:download:`envoy.yaml <_include/jaeger-tracing/envoy.yaml>`) and setup to propagate the spans generated
by the Jaeger tracer to a Jaeger cluster (trace driver setup
in :download:`envoy.yaml <_include/jaeger-tracing/envoy.yaml>`).

Before routing a request to the appropriate service Envoy or the application, Envoy will take
care of generating the appropriate spans for tracing (parent/child context spans).
At a high-level, each span records the latency of upstream API calls as well as information
needed to correlate the span with other related spans (e.g., the trace ID).

One of the most important benefits of tracing from Envoy is that it will take care of
propagating the traces to the Jaeger service cluster. However, in order to fully take advantage
of tracing, the application has to propagate trace headers that Envoy generates, while making
calls to other services. In the sandbox we have provided, the simple aiohttp app
(see trace function in :download:`examples/_shared/python/tracing/service.py <_include/_shared/python/tracing/service.py>`) acting as service1 propagates
the trace headers while making an outbound call to service2.

The front Envoy also adds some tags of its own to the spans that it creates, with ``custom_tags``.

Step 1: Build the sandbox
*************************

To build this sandbox example, and start the example apps run the following commands:

.. code-block:: console

    $ pwd
    examples/jaeger-tracing
    $ docker compose pull
    $ docker compose up --build -d
    $ docker compose ps
    NAME                           IMAGE                        COMMAND                  SERVICE       CREATED          STATUS                    PORTS
    jaeger-tracing-front-envoy-1   jaeger-tracing-front-envoy   "/docker-entrypoint.…"   front-envoy   43 seconds ago   Up 20 seconds             0.0.0.0:10000->10000/tcp
    jaeger-tracing-jaeger-1        jaeger-tracing-jaeger        "/go/bin/all-in-one-…"   jaeger        43 seconds ago   Up 25 seconds (healthy)   4317-4318/tcp, 5775/udp, 5778/tcp, 9411/tcp, 14250/tcp, 14268/tcp, 6831-6832/udp, 0.0.0.0:16686->16686/tcp
    jaeger-tracing-service1-1      jaeger-tracing-service1      "/usr/local/bin/star…"   service1      43 seconds ago   Up 42 seconds (healthy)
    jaeger-tracing-service2-1      jaeger-tracing-service2      "/usr/local/bin/star…"   service2      43 seconds ago   Up 42 seconds (healthy)

Step 2: Generate some load
**************************

You can now send a request to service1 via the front-envoy as follows:

.. code-block:: console

    $ curl -v localhost:10000/trace/1
    curl -v localhost:10000/trace/1
    * Host localhost:10000 was resolved.
    * IPv6: ::1
    * IPv4: 127.0.0.1
    *   Trying [::1]:10000...
    * Connected to localhost (::1) port 10000
    > GET /trace/1 HTTP/1.1
    > Host: localhost:10000
    > User-Agent: curl/8.6.0
    > Accept: */*
    >
    < HTTP/1.1 200 OK
    < content-type: text/plain; charset=utf-8
    < content-length: 79
    < date: Wed, 06 Nov 2024 17:06:59 GMT
    < server: envoy
    < x-envoy-upstream-service-time: 37
    <
    Hello from behind Envoy (service 1)! hostname 1445fe2bbcb3 resolved 172.20.0.4
    * Connection #0 to host localhost left intact


Step 3: View the traces in Jaeger UI
************************************

Point your browser to http://localhost:16686 . You should see the Jaeger dashboard.
Set the service to "front-proxy" and hit 'Find Traces'. You should see traces from the front-proxy.
Click on a trace to explore the path taken by the request from front-proxy to service1
to service2, as well as the latency incurred at each hop.

The trace should look similar to the image below:

.. image:: /start/sandboxes/_include/jaeger-tracing/_static/jaeger_tracing.png

Step 4: Add your own tags to a span
***********************************

A span has tags, which say something about the request that it is for, and which you can search for
and filter on in Jaeger. Envoy adds some to every span, such as the response code. You can add your own
with ``custom_tags``, in the ``tracing`` configuration of the HTTP connection manager.

The front Envoy is configured with one of each of the kinds of tag that there are:

.. yamlinclude:: _include/jaeger-tracing/envoy.yaml
    :path:
       static_resources.listeners[0]
       filter_chains[0]
       filters[name=envoy.filters.network.http_connection_manager]
       typed_config.tracing.custom_tags

``literal``
    The tag always has the value that is given.

``request_header``
    The value is taken from a header of the request, here its path.

``environment``
    The value is taken from the environment that Envoy was started with, here the name of its host.

``metadata``
    The value is taken from the metadata of the request, which is set by a filter. Here that is a
    Lua filter, which is also in :download:`envoy.yaml <_include/jaeger-tracing/envoy.yaml>`:

    .. yamlinclude:: _include/jaeger-tracing/envoy.yaml
        :path:
           static_resources.listeners[0]
           filter_chains[0]
           filters[name=envoy.filters.network.http_connection_manager]
           typed_config.http_filters[name=envoy.filters.http.lua]

In the Jaeger UI, click on the ``front-proxy`` span of a trace, and open its ``Tags``.

You can also ask the Jaeger API for the tags of the last trace from the ``front-proxy``:

.. code-block:: console

    $ curl -s "localhost:16686/api/traces?service=front-proxy&limit=1" \
        | jq '[.data[0].spans[].tags[] | select(.key | startswith("tag_"))] | from_entries'
    {
      "tag_env_hostname": "71ecb1fdf16f",
      "tag_literal": "literal value",
      "tag_metadata": "hello from lua",
      "tag_request_header": "/trace/1"
    }

Only the front Envoy is configured with these, so the spans from ``service1`` and ``service2`` do not
have them.

.. seealso::

   :ref:`Request tracing <arch_overview_tracing>`
      Learn more about using Envoy's request tracing.

   `Jaeger <https://jaegertracing.io/>`_
      Jaeger tracing website.
