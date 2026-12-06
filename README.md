# weblogic-gpmsystem-k8s
Deploying Sample application with Weblogic on Kubernetes. It consists of 4 domains, namely apel, jeruk, nanas, and mangga. Each of them are deployed with nodeport with corresponding port: 31180,31280,31380, and 31480.

## Tech Stacks
- Kubernetes on Talos Linux
- Weblogic Operator
- Istio with Ambient Mode
- SeaweedFS for Persistent Volume using FUSE

## Example Domain Deployment.
![deployment](src/deployment.png)

External traffic enters the Kubernetes cluster through dedicated `NodePort` listeners managed by the **Istio Gateway API** (`Gateway` + `HTTPRoute`), routing each port directly to its isolated **WebLogic Server** domain (`Admin Server` + `Managed Server Cluster`).

| WebLogic Domain | External NodePort | Gateway Listener | HTTPRoute | Target Backend Service |
| :--- | :--- | :--- | :--- | :--- |
| **apel** | `31180` | `http-apel` (`31180`) | `apel-route` | `apel-cluster-cluster1:8001` |
| **jeruk** | `31280` | `http-jeruk` (`31280`) | `jeruk-route` | `jeruk-cluster-cluster1:8001` |
| **nanas** | `31380` | `http-nanas` (`31380`) | `nanas-route` | `nanas-cluster-cluster1:8001` |
| **mangga** | `31480` | `http-mangga` (`31480`) | `mangga-route` | `mangga-cluster-cluster1:8001` |

## Installation

### Installing Kubernetes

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

