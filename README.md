# Weblogic on Kubernetes GPM system Example App
Deploying Sample application with Weblogic on Kubernetes. It consists of 4 domains, namely apel, jeruk, mangga, and nanas. Each of them are deployed with nodeport with corresponding port: 31180, 31280, 31380, and 31480.

## Tech Stacks
- Kubernetes on Talos Linux
- Weblogic Operator (Model in Image with WDT Auxiliary Images) or (Domain in PV with SeaweedFS FUSE Mount)
- Istio with Ambient Mode

## Example Domain Deployment
![deployment](src/deployment.png)

External traffic enters the Kubernetes cluster through dedicated `NodePort` listeners managed by the **Istio Gateway API** (`Gateway` + `HTTPRoute`), routing each port directly to its isolated **WebLogic Server** domain (`Admin Server` + `Managed Server Cluster`).

| WebLogic Domain | Namespace | Deployment Model | External NodePort (HTTP / HTTPS) | Gateway | HTTPRoute | Target Backend Service |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **apel** | `apel-gpmsystem-ns` | Domain in PV (`PersistentVolume`) | `31180` / `31181` | `apel-weblogic-gateway` | `apel-gpmsystem` | `apel-gpmsystem-cluster-cluster1:8001` |
| **jeruk** | `jeruk-gpmsystem-ns` | Domain in PV (`PersistentVolume`) | `31280` / `31281` | `jeruk-weblogic-gateway` | `jeruk-gpmsystem` | `jeruk-gpmsystem-cluster-cluster1:8001` |
| **mangga** | `mangga-gpmsystem-ns` | Model in Image (`FromModel`) | `31380` / `31381` | `mangga-weblogic-gateway` | `mangga-gpmsystem` | `mangga-gpmsystem-cluster-cluster1:8001` |
| **nanas** | `nanas-gpmsystem-ns` | Model in Image (`FromModel`) | `31480` / `31481` | `nanas-weblogic-gateway` | `nanas-gpmsystem` | `nanas-gpmsystem-cluster-cluster1:8001` |

### Domain Resource Relationships

Each domain (`apel`, `jeruk`, `mangga`, `nanas`) lives in its own `<domain>-gpmsystem-ns` namespace. All domains share the same **traffic routing** (`10-gateway.yaml`), while provisioning differs between **Domain in PV** (`apel`, `jeruk`) and **Model in Image** (`mangga`, `nanas`).

#### 1. Traffic Routing (`10-gateway.yaml`)

```mermaid
flowchart LR
  Client["External Client"] -->|"NodePort 31x80"| GW["Gateway (domain-weblogic-gateway)"]
  Opts["ConfigMap (gateway-options)"] -.->|"NodePort and Affinity"| GW
  GW --> Route["HTTPRoute (domain-gpmsystem)"]
  Route -->|"/domain"| ClusterSvc["Cluster Service :8001"]
  Route -->|"/"| AdminSvc["Admin Service :7001"]
  ClusterSvc --> Managed["Managed Pods (cluster1)"]
  AdminSvc --> Admin["Admin Pod (admin-server)"]
```

#### 2a. Domain in PV (`apel`, `jeruk`)

```mermaid
flowchart LR
  Op["WebLogic Operator"] -->|"watches"| Domain["Domain (PersistentVolume)"]
  Domain -->|"references"| Cluster["Cluster (cluster1)"]
  Secrets["Secrets (admin and pull)"] -.->|"credentials"| Domain

  Domain -->|"initializeDomainOnPV"| Job["Introspector Job"]
  Base["Base Image (weblogic 14.1.2)"] --> Job
  Aux["Aux Image (WDT + WAR)"] --> Job

  Job -->|"writes domain home"| PVC["SeaweedFS PVC (2Gi RWX)"]
  PVC -->|"/shared"| Admin["Admin Pod (/shared/domains)"]
  PVC -->|"/shared"| Managed["Managed Pods (/shared/domains)"]
  Cluster -->|"scales"| Managed
```

#### 2b. Model in Image (`mangga`, `nanas`)

```mermaid
flowchart LR
  Op["WebLogic Operator"] -->|"watches"| Domain["Domain (FromModel)"]
  Domain -->|"references"| Cluster["Cluster (cluster1)"]
  Secrets["Secrets (admin, runtime encryption, pull)"] -.->|"credentials"| Domain

  Base["Base Image (weblogic 14.1.2)"] -->|"runtime"| Introspector["Introspector Job"]
  Aux["Aux Image (WDT + WAR)"] -->|"initContainer /auxiliary"| Introspector
  Domain -->|"creates"| Introspector

  Introspector -->|"encrypted model config"| Admin["Admin Pod (/u01/domains)"]
  Introspector -->|"encrypted model config"| Managed["Managed Pods (/u01/domains)"]
  Aux -->|"initContainer /auxiliary"| Admin
  Aux -->|"initContainer /auxiliary"| Managed
  Cluster -->|"scales"| Managed
```

### Multi-Domain Cluster Overview

Shared cluster services (`istio-system`, `weblogic-operator`, and `seaweedfs` for `Domain in PV`) serve all four isolated domain namespaces:

```mermaid
flowchart LR
  subgraph Shared["Shared Cluster Services"]
    direction TB
    Istio["Istio Ambient (istio-system)"]
    WLO["WebLogic Operator (weblogic-operator)"]
    SWFS["SeaweedFS CSI (seaweedfs)"]
  end

  subgraph PVDomains["Domain in PV (SeaweedFS RWX)"]
    direction TB
    Apel["apel-gpmsystem-ns (:31180)"]
    Jeruk["jeruk-gpmsystem-ns (:31280)"]
  end

  subgraph MiiDomains["Model in Image (FromModel)"]
    direction TB
    Mangga["mangga-gpmsystem-ns (:31380)"]
    Nanas["nanas-gpmsystem-ns (:31480)"]
  end

  Istio -->|"Gateway"| PVDomains
  Istio -->|"Gateway"| MiiDomains
  WLO -->|"Operator"| PVDomains
  WLO -->|"Operator"| MiiDomains
  SWFS -->|"2Gi RWX PVC"| PVDomains
```

## Installation

### Installing Kubernetes
This project runs on **Kubernetes on Talos Linux**, and can also be deployed on other Kubernetes cluster setups. Reference cluster provisioning repositories:

- **Talos Linux (KVM):** https://github.com/geraldapm/talos-kvm
- **openSUSE MicroOS (RKE2):** https://github.com/geraldapm/microos-rke2
- **openSUSE MicroOS (kubeadm):** https://github.com/geraldapm/microos-kubeadm
- **Flatcar Container Linux (HA Ignition):** https://github.com/geraldapm/flatcar-ha-ignition
- **openSUSE MicroOS (K3s):** https://github.com/geraldapm/microos-k3s

### Installing Istio with Ambient Mode
Execute the following command:
```bash
helm repo add istio https://blob.istio.io/istio-release/charts --force-update
helm repo update istio

helm install istio-base istio/base -n istio-system --create-namespace

kubectl label namespace istio-system \
  pod-security.kubernetes.io/enforce=privileged \
  pod-security.kubernetes.io/audit=privileged \
  pod-security.kubernetes.io/warn=privileged

helm install istiod istio/istiod --namespace istio-system --set profile=ambient
helm install istio-cni istio/cni -n istio-system --set profile=ambient
helm install ztunnel istio/ztunnel -n istio-system
```
### Installing SeaweedFS with hostPath
SeaweedFS provides `ReadWriteMany` (`RWX`) persistent volumes (`seaweedfs-weblogic` StorageClass) for the WebLogic `Domain` homes (`PersistentVolume` mode).

1. Install SeaweedFS using [seaweedfs/seaweedfs-values.yaml](./seaweedfs/seaweedfs-values.yaml):
```bash
helm repo add seaweedfs https://seaweedfs.github.io/seaweedfs/helm
helm install seaweedfs seaweedfs/seaweedfs -n seaweedfs --create-namespace -f seaweedfs/seaweedfs-values.yaml

kubectl label namespace seaweedfs \
  pod-security.kubernetes.io/enforce=privileged \
  pod-security.kubernetes.io/audit=privileged \
  pod-security.kubernetes.io/warn=privileged
```

2. Install the SeaweedFS CSI driver:
```bash
helm repo add seaweedfs-csi-driver https://seaweedfs.github.io/seaweedfs-csi-driver/helm
helm repo update
helm upgrade --install seaweedfs-csi-driver seaweedfs-csi-driver/seaweedfs-csi-driver \
  --namespace seaweedfs \
  --set seaweedfsFiler=seaweedfs-filer.seaweedfs:8888 \
  --set-json 'mountExtraArgs=["-readerCacheSizeMB=256","-memoryLimitMB=1024"]'
```

3. Apply the SeaweedFS StorageClass for Weblogic Workloads
```bash
kubectl apply -f seaweedfs/seaweedfs-weblogic.yaml
```

### Installing Weblogic Operator
- Create necessary resources (namespace and service account)
```bash
kubectl create ns weblogic-operator
kubectl create sa -n weblogic-operator weblogic-operator
```

- Add Helm repo
```bash
helm repo add weblogic-operator https://oracle.github.io/weblogic-kubernetes-operator/charts --force-update
```

- Install Weblogic Operator
```bash
helm install weblogic-operator weblogic-operator/weblogic-operator \
  --namespace weblogic-operator \
  --set serviceAccount=weblogic-operator \
  --wait
```

- Label your worker node with node-role worker
```bash
kubectl label node <NODENAME> node-role.kubernetes.io/worker=
```

## Deploying WebLogic Domains

Each domain (`apel`, `jeruk`, `mangga`, `nanas`) lives under `domains/<domain>/` and uses one of two WebLogic Operator deployment modes:
- **Domain in PV (`apel`, `jeruk`)**: `domainHomeSourceType: PersistentVolume` (`initializeDomainOnPV`) with a WDT auxiliary image (`domainCreationImages`) and a `2Gi` `RWX` PVC backed by `seaweedfs-weblogic` mounted at `/shared`.
- **Model in Image (`mangga`, `nanas`)**: `domainHomeSourceType: FromModel` with a WDT auxiliary image (`spec.configuration.model.auxiliaryImages`), `runtimeEncryptionSecret`, and no persistent volume.

```text
domains/<domain>/
├── 10-gateway.yaml   # Namespace (<domain>-gpmsystem-ns), Gateway ConfigMap, Gateway, HTTPRoute
├── 20-secrets.yaml   # WebLogic admin credentials & runtime encryption secrets
├── 30-domain.yaml    # WebLogic Cluster and Domain (Model in Image) or (Domain in PV)
└── wdt/
    ├── model.yaml
    ├── model.properties
    └── archive/wlsdeploy/applications/<domain>/
```

### 1. Build and Push Auxiliary Images
Use [scripts/build-aux-image.sh](./scripts/build-aux-image.sh) (or the GitHub Actions workflow [.github/workflows/build-aux-images.yml](./.github/workflows/build-aux-images.yml)) to package each domain's WDT application archive (`archive.zip`) and build `docker.io/geraldapm/<domain>-gpmsystem-aux-image:v1` with WebLogic Image Tool (`imagetool.sh`):

```bash
# Build all 4 domain auxiliary images
./scripts/build-aux-image.sh

# Build and push all 4 images to the container registry
./scripts/build-aux-image.sh --push

# Or build and push a single domain
./scripts/build-aux-image.sh --push nanas
```

### 2. Apply Gateways and Namespaces
Apply `10-gateway.yaml` for each domain first so the `<domain>-gpmsystem-ns` namespaces exist with the required labels (`istio.io/dataplane-mode: ambient`, `weblogic-operator: enabled`, `app: weblogic`):

```bash
for domain in apel jeruk mangga nanas; do
  kubectl apply -f "domains/${domain}/10-gateway.yaml"
done
```

### 3. Create Oracle Container Registry Pull Secrets
Each domain pulls `container-registry.oracle.com/middleware/weblogic:14.1.2.0-generic-jdk17-ol8` using the `weblogic-repo-credentials` image pull secret inside its own namespace:

```bash
for domain in apel jeruk mangga nanas; do
  kubectl create secret docker-registry weblogic-repo-credentials \
    --docker-server=container-registry.oracle.com \
    --docker-username=<YOUR_ORACLE_REGISTRY_USERNAME> \
    --docker-password=<YOUR_ORACLE_REGISTRY_SSO_TOKEN> \
    --docker-email=<YOUR_EMAIL> \
    -n "${domain}-gpmsystem-ns"
done
```

> **Note:** If your auxiliary images (`docker.io/geraldapm/<domain>-gpmsystem-aux-image:v1`) are in a private Docker Hub repository, create or include credentials for `docker.io` in `imagePullSecrets` as well.

### 4. Apply Domain Secrets and WebLogic Domains
Apply `20-secrets.yaml` and `30-domain.yaml` for all domains:
- For **Domain in PV** (`apel`, `jeruk`), the operator runs an introspector job (`initializeDomainOnPV`) to create the `seaweedfs-weblogic` PVC and populate the domain home at `/shared/domains/<domain>-gpmsystem`, then starts `admin-server` and `cluster1` mounting `/shared`.
- For **Model in Image** (`mangga`, `nanas`), the operator runs an introspector job using `runtimeEncryptionSecret` and mounts the WDT auxiliary image via init container at `/auxiliary` to generate the domain home at `/u01/domains/<domain>-gpmsystem` inside each server pod.

```bash
for domain in apel jeruk mangga nanas; do
  kubectl apply -f "domains/${domain}/20-secrets.yaml"
  kubectl apply -f "domains/${domain}/30-domain.yaml"
done
```

> **Security note:** The sample `20-secrets.yaml` files contain default base64-encoded credentials (`admin` / `Ng0picoy#`). Replace them before deploying outside a lab environment.

### 5. Verify the Deployment
Check pods, services, WebLogic domains/clusters, gateways, and HTTPRoutes across all four namespaces (add `pvc` for `apel` and `jeruk` to inspect their `seaweedfs-weblogic` volumes):

```bash
for domain in apel jeruk mangga nanas; do
  echo "=== ${domain}-gpmsystem-ns ==="
  kubectl get pods,svc,domain,cluster,gateway,httproute -n "${domain}-gpmsystem-ns"
done

# Optional: inspect PVCs for Domain in PV namespaces
kubectl get pvc -n apel-gpmsystem-ns
kubectl get pvc -n jeruk-gpmsystem-ns
```

For Example with ***apel-gpmsystem-ns***:
```bash
=== apel-gpmsystem-ns ===
NAME                                              READY   STATUS    RESTARTS      AGE
pod/apel-gpmsystem-admin-server                   1/1     Running   1 (17m ago)   20m
pod/apel-gpmsystem-cluster1-server1               1/1     Running   0             14m
pod/apel-gpmsystem-cluster1-server2               1/1     Running   0             14m
pod/apel-weblogic-gateway-istio-65b79648d-vm2zb   1/1     Running   0             32m

NAME                                      TYPE        CLUSTER-IP     EXTERNAL-IP   PORT(S)                                      AGE
service/apel-gpmsystem-admin-server       ClusterIP   None           <none>        7001/TCP                                     20m
service/apel-gpmsystem-cluster-cluster1   ClusterIP   10.97.80.94    <none>        8001/TCP                                     14m
service/apel-gpmsystem-cluster1-server1   ClusterIP   None           <none>        8001/TCP                                     14m
service/apel-gpmsystem-cluster1-server2   ClusterIP   None           <none>        8001/TCP                                     14m
service/apel-weblogic-gateway-istio       NodePort    10.104.51.54   <none>        15021:31344/TCP,80:31180/TCP,443:31181/TCP   32m

NAME                                    AGE
domain.weblogic.oracle/apel-gpmsystem   32m

NAME                                              AGE
cluster.weblogic.oracle/apel-gpmsystem-cluster1   32m

NAME                                                      CLASS   ADDRESS                                                           PROGRAMMED   AGE
gateway.gateway.networking.k8s.io/apel-weblogic-gateway   istio   apel-weblogic-gateway-istio.apel-gpmsystem-ns.svc.cluster.local   True         32m

NAME                                                 HOSTNAMES   AGE
httproute.gateway.networking.k8s.io/apel-gpmsystem               32m
```

Wait until the introspector job completes and `<domain>-gpmsystem-admin-server` plus `<domain>-gpmsystem-cluster1-server1` are `Running` and `Ready`.

### 6. Access the Applications and Admin Console
Once pods and gateways are ready, reach each domain through any Kubernetes node IP (`<NODE_IP>`) using its HTTP NodePort:

| Domain | Sample App URL | Admin Console / Remote Console URL |
| :--- | :--- | :--- |
| **apel** | `http://<NODE_IP>:31180/apel` | `http://<NODE_IP>:31180/` |
| **jeruk** | `http://<NODE_IP>:31280/jeruk` | `http://<NODE_IP>:31280/` |
| **mangga** | `http://<NODE_IP>:31380/mangga` | `http://<NODE_IP>:31380/` |
| **nanas** | `http://<NODE_IP>:31480/nanas` | `http://<NODE_IP>:31480/` |

Example connection from Weblogic Remote Console:
![remote-console](src/remote-console.png)

### 7. Cleanup
To remove all deployed domains and their namespaces:

```bash
for domain in apel jeruk mangga nanas; do
  kubectl delete -f "domains/${domain}/"
done
```

