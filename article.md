

Today, NGF supports several forms of authN/Z out of the box, mainly via the AuthenticationFilter. The filter works perfectly for fast, low touch evaluation, mostly performing one-dimensional checks against values in the HTTP URI or headers. As the complexity of the policies grow, programming them with Kubernetes manifests and keeping track across namespaces/clusters can be a chore real quick. Often, you see platform teams start offloading the policy definitions/decision making to another system to simplify the management of the policies, with Open Policy Agent (OPA) being one such solution.

Whilst mature, OPA has been coming up in many of my recent conversations for enterprises looking to tackle agent identity - it gets complex when you have agents talking to agents, tracking and policing who is allowed to what, on behalf of who, gets messy (that's a topic for another post). With that in mind, I want to first prime our readers here by exploring the capability of enforcing complex authZ on NGINX Gateway Fabric with a little help from OPA.

I've previously explored data plane programmability on NGINX Gateway Fabric, where NGINX Gateway Fabric intercepts requests/responses and hands it over to NGINX Javascript for complex evaluations. We can leverage the same to get NGF to query OPA via NJS, checking if a client is allowed to make certain requests.

How it's done

First we need an OPA deployed and a policy defined. I'm not an OPA expert, but here's a little policy written with AI's help - for this example, the key outcome is to inspect and prevent
- overstepping role limits (read-only vs ability to perform fund transfers, or exceeding transfer limits in dollar amount)
- impersonation (role mismatch in ID token vs payload)

With the policy loaded ( see OPA deployment), we can

OPA exposes a [Data API](https://www.openpolicyagent.org/docs/rest-api#data-api)

Given that OPA exposes a a REST API for policy evaluate,

we  we can use NGINX Javascript to make  by injecting NGINX Javascript into NGINX Gateway Fabric to intercept the request
, a split between the Policy Decision Point and Policy Enforcement Point


Continuing on my previous article on data plane programmability, I want to now walk you through a more advanced use case of enforcing complex authorization policies on NGF, with a little help from OPA along the way.