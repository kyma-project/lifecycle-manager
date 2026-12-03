
# Image URL to use all building/pushing image targets
APP_NAME = lifecycle-manager
IMG_REPO := $(DOCKER_PUSH_REPOSITORY)$(DOCKER_PUSH_DIRECTORY)
IMG_NAME := $(IMG_REPO)/$(APP_NAME)
IMG := $(IMG_NAME):$(DOCKER_TAG)
BUILD_VERSION := from_makefile

# ENVTEST_K8S_VERSION refers to the version of kubebuilder assets to be downloaded by envtest binary.
ENVTEST_K8S_VERSION = $(shell yq e '.envtest_k8s' ./versions.yaml)
ENVTEST_VERSION = $(shell yq e '.envtest' ./versions.yaml)

# Get the currently used golang install path (in GOPATH/bin, unless GOBIN is set)
ifeq (,$(shell go env GOBIN))
GOBIN=$(shell go env GOPATH)/bin
else
GOBIN=$(shell go env GOBIN)
endif

# Setting SHELL to bash allows bash commands to be executed by recipes.
# This is a requirement for 'setup-envtest.sh' in the test target.
# Options are set to exit when a recipe line exits non-zero or a piped command fails.
SHELL = /usr/bin/env bash -o pipefail
.SHELLFLAGS = -ec

# FIPS140 Module version
FIPS140_MODULE_VERSION := v1.0.0

# Go command with FIPS140 Module enabled
GO := GOFIPS140=$(FIPS140_MODULE_VERSION) go

.PHONY: all
all: build

##@ General

# The help target prints out all targets with their descriptions organized
# beneath their categories. The categories are represented by '##@' and the
# target descriptions by '##'. The awk commands is responsible for reading the
# entire set of makefiles included in this invocation, looking for lines of the
# file as xyz: ## something, and then pretty-format the target and help. Then,
# if there's a line with ##@ something, that gets pretty-printed as a category.
# More info on the usage of ANSI control characters for terminal formatting:
# https://en.wikipedia.org/wiki/ANSI_escape_code#SGR_parameters
# More info on the awk command:
# http://linuxcommand.org/lc3_adv_awk.php

.PHONY: help
help: ## Display this help.
	@awk 'BEGIN {FS = ":.*##"; printf "\nUsage:\n  make \033[36m<target>\033[0m\n"} /^[a-zA-Z_0-9-]+:.*?##/ { printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2 } /^##@/ { printf "\n\033[1m%s\033[0m\n", substr($$0, 5) } ' $(MAKEFILE_LIST)

##@ Development

.PHONY: manifests
manifests: controller-gen ## Generate WebhookConfiguration, ClusterRole and CustomResourceDefinition objects.
	$(CONTROLLER_GEN) rbac:roleName=controller-manager crd webhook paths="./..." paths="!./api/applyconfigurations/gardener/..." output:crd:artifacts:config=config/crd/bases output:rbac:dir=config/rbac/common

.PHONY: test-crd
test-crd: controller-gen ## Generate crd for test
	$(CONTROLLER_GEN) crd paths="./config/samples/component-integration-installed/crd/..." output:crd:artifacts:config=config/samples/component-integration-installed/crd

.PHONY: generate-openapi-schema
generate-openapi-schema: manifests ## Generate OpenAPI schema from CRD YAMLs for applyconfiguration-gen.
	$(GO) run ./hack/crd-to-openapi/main.go

.PHONY: generate-applyconfiguration
generate-applyconfiguration: applyconfiguration-gen manifests generate-openapi-schema ## Generate applyconfiguration types.
	cd api && $(APPLYCONFIGURATION_GEN) \
		--output-dir ./applyconfigurations \
		--output-pkg github.com/kyma-project/lifecycle-manager/api/applyconfigurations \
		--go-header-file ../hack/boilerplate.go.txt \
		--openapi-schema ../hack/crd-to-openapi/openapi.json \
		./v1beta2
	cd api && $(APPLYCONFIGURATION_GEN) \
		--output-dir ./applyconfigurations/gardener \
		--output-pkg github.com/kyma-project/lifecycle-manager/api/applyconfigurations/gardener \
		--go-header-file ../hack/boilerplate.go.txt \
		--external-applyconfigurations k8s.io/api/core/v1.SecretReference:k8s.io/client-go/applyconfigurations/core/v1 \
		github.com/gardener/cert-management/pkg/apis/cert/v1alpha1

.PHONY: generate
generate: controller-gen generate-applyconfiguration ## Generate code containing DeepCopy, DeepCopyInto, and DeepCopyObject method implementations.
	$(CONTROLLER_GEN) object:headerFile="hack/boilerplate.go.txt" paths="./..." paths="!./api/applyconfigurations/gardener/..."

.PHONY: vet
vet: ## Run go vet against code.
	go vet ./...

.PHONY: envtest-dir
envtest-dir:
	echo "$(shell $(ENVTEST) use $(ENVTEST_K8S_VERSION) -p path)"

.PHONY: test
test: unittest-maintenancewindows unittest-api unittest-klm manifests test-crd generate fmt vet envtest ## Run tests.
	KUBEBUILDER_ASSETS="$(shell $(ENVTEST) use $(ENVTEST_K8S_VERSION) -p path)" $(GO) test `go list ./tests/integration/...` -ginkgo.flake-attempts 10

.PHONY: unittest-klm
unittest-klm: ## Run the unit test suite.
	$(GO) test `go list ./... | grep -v /tests/` -coverprofile cover.out -coverpkg=./...

.PHONY: unittest-api
unittest-api: ## Run the unit test suite.
	cd api && make test

.PHONY: unittest-maintenancewindows
unittest-maintenancewindows: ## Run the unit test suite.
	cd maintenancewindows && make test

.PHONY: dry-run-control-plane
dry-run-control-plane: kustomize manifests
	cd config/manager && $(KUSTOMIZE) edit set image controller=${IMG}
	mkdir -p dry-run
	$(KUSTOMIZE) build config/control-plane > dry-run/manifests.yaml

##@ Build

.PHONY: build
build: generate fmt vet ## Build manager binary.
	$(GO) build -ldflags="-X 'main.buildVersion=${BUILD_VERSION}'" -o bin/manager cmd/main.go

.PHONY: build-for-codeql
build-for-codeql: ## Compile all packages for CodeQL analysis (no codegen, no output).
	$(GO) build -o /dev/null ./...

.PHONY: run
run: manifests generate fmt vet ## Run a controller from your host.
	$(GO) run ./cmd/main.go

.PHONY: docker-build
docker-build: ## Build docker image with the manager.
	docker build -t ${IMG} .

.PHONY: docker-push
docker-push: ## Push docker image with the manager.
ifneq (,$(GCR_DOCKER_PASSWORD))
	docker login $(IMG_REGISTRY) -u oauth2accesstoken --password $(GCR_DOCKER_PASSWORD)
endif
	docker push ${IMG}

##@ Deployment

ifndef ignore-not-found
  ignore-not-found = false
endif

.PHONY: install
install: manifests kustomize ## Install CRDs into the K8s cluster specified in ~/.kube/config.
	$(KUSTOMIZE) build config/crd | kubectl apply -f -

.PHONY: uninstall
uninstall: manifests kustomize ## Uninstall CRDs from the K8s cluster specified in ~/.kube/config. Call with ignore-not-found=true to ignore resource not found errors during deletion.
	$(KUSTOMIZE) build config/crd | kubectl delete --ignore-not-found=$(ignore-not-found) -f -

.PHONY: local-deploy-with-watcher
local-deploy-with-watcher: generate kustomize ## Deploy the controller locally with the watcher component using cert-manager for certificate management.
	cd config/manager && $(KUSTOMIZE) edit set image controller=${IMG}
	$(KUSTOMIZE) build config/watcher_local_test | kubectl apply -f -

.PHONY: local-deploy-with-watcher-gcm
local-deploy-with-watcher-gcm: generate kustomize ## Deploy the controller locally with the watcher component using Gardener's cert-manager for certificate management.
	cd config/manager && $(KUSTOMIZE) edit set image controller=${IMG}
	$(KUSTOMIZE) build config/watcher_local_test_gcm | kubectl apply -f -

.PHONY: undeploy
undeploy: ## Undeploy controller from the K8s cluster specified in ~/.kube/config. Call with ignore-not-found=true to ignore resource not found errors during deletion.
	$(KUSTOMIZE) build config/control-plane | kubectl delete --ignore-not-found=$(ignore-not-found) -f -

## Location to install dependencies to
LOCALBIN ?= $(shell pwd)/bin
$(LOCALBIN):
	mkdir -p $(LOCALBIN)

## Tool Binaries

KUSTOMIZE ?= $(LOCALBIN)/kustomize
CONTROLLER_GEN ?= $(LOCALBIN)/controller-gen
APPLYCONFIGURATION_GEN ?= $(LOCALBIN)/applyconfiguration-gen
ENVTEST ?= $(LOCALBIN)/setup-envtest
GOLANG_CI_LINT = $(LOCALBIN)/golangci-lint

## Tool Versions
KUSTOMIZE_VERSION ?= v$(shell yq e '.kustomize' ./versions.yaml)
CONTROLLER_TOOLS_VERSION ?= v$(shell yq e '.controllerTools' ./versions.yaml)
APPLYCONFIGURATION_GEN_VERSION ?= v$(shell yq e '.applyconfiguration_gen' ./versions.yaml)
GOLANG_CI_LINT_VERSION ?= v$(shell yq e '.golangciLint' ./versions.yaml)
YAMLLINT_VERSION ?= $(shell yq e '.yamllint' ./versions.yaml)

## Tool Install Targets

.PHONY: install-golangci-lint
install-golangci-lint:
	curl -sSfL https://raw.githubusercontent.com/golangci/golangci-lint/HEAD/install.sh | sh -s -- -b $(LOCALBIN) $(GOLANG_CI_LINT_VERSION)

.PHONY: install-yamllint
install-yamllint: $(LOCALBIN)
	python3 -m pip install --target $(LOCALBIN)/yamllint-$(YAMLLINT_VERSION) yamllint==$(YAMLLINT_VERSION)

## Tool Execution Targets

.PHONY: kustomize
kustomize: $(KUSTOMIZE) ## Download kustomize locally if necessary.
$(KUSTOMIZE): $(LOCALBIN)
	GOBIN=$(LOCALBIN) $(GO) install sigs.k8s.io/kustomize/kustomize/v5@$(KUSTOMIZE_VERSION)

.PHONY: controller-gen
controller-gen: $(CONTROLLER_GEN) ## Download controller-gen locally if necessary.
$(CONTROLLER_GEN): $(LOCALBIN)
	GOBIN=$(LOCALBIN) $(GO) install sigs.k8s.io/controller-tools/cmd/controller-gen@$(CONTROLLER_TOOLS_VERSION)

.PHONY: applyconfiguration-gen
applyconfiguration-gen: $(APPLYCONFIGURATION_GEN) ## Download applyconfiguration-gen locally if necessary.
$(APPLYCONFIGURATION_GEN): $(LOCALBIN)
	GOBIN=$(LOCALBIN) $(GO) install k8s.io/code-generator/cmd/applyconfiguration-gen@$(APPLYCONFIGURATION_GEN_VERSION)

.PHONY: envtest
envtest: $(ENVTEST) ## Download envtest-setup locally if necessary.
$(ENVTEST): $(LOCALBIN)
	GOBIN=$(LOCALBIN) $(GO) install sigs.k8s.io/controller-runtime/tools/setup-envtest@release-$(ENVTEST_VERSION)

.PHONY: fmt
fmt: ## Run go fmt against code.
	go fmt ./...

.PHONY: lint
lint: install-golangci-lint ## Run golangci-lint against code.
	$(LOCALBIN)/golangci-lint run --verbose -c .golangci.yaml
	pushd api; $(LOCALBIN)/golangci-lint run --verbose -c ../.golangci.yaml; popd
	pushd maintenancewindows; $(LOCALBIN)/golangci-lint run --verbose -c ../.golangci.yaml; popd

PKG ?= ./...

.PHONY: lint-fix
lint-fix: lint-fix-pkg lint-fix-api lint-fix-maintenancewindows ## Run golangci-lint with autofix against all modules.

.PHONY: lint-fix-pkg
lint-fix-pkg: install-golangci-lint ## Run golangci-lint with autofix on the root module. Usage: make lint-fix-pkg PKG=./internal/service/...
	$(LOCALBIN)/golangci-lint run --fix -c .golangci.yaml "$(PKG)"

.PHONY: lint-fix-api
lint-fix-api: install-golangci-lint ## Run golangci-lint with autofix on the api module. Usage: make lint-fix-api PKG=./v1beta2/...
	pushd api; $(LOCALBIN)/golangci-lint run --fix -c ../.golangci.yaml "$(PKG)"; popd

.PHONY: lint-fix-maintenancewindows
lint-fix-maintenancewindows: install-golangci-lint ## Run golangci-lint with autofix on the maintenancewindows module.
	pushd maintenancewindows; $(LOCALBIN)/golangci-lint run --fix -c ../.golangci.yaml "$(PKG)"; popd

.PHONY: lint-yaml
lint-yaml: install-yamllint ## Run yamllint against repository.
	PYTHONPATH=$(LOCALBIN)/yamllint-$(YAMLLINT_VERSION) python3 -m yamllint -c .yamllint.yml --no-warnings .

.PHONY: bump-go-version
bump-go-version: ## Bump Go version. Usage: make bump-go-version GO_VERSION=1.27.3
	./scripts/bump-go-version.sh $(GO_VERSION)

.PHONY: update-istio-checksums
update-istio-checksums: ## Update istio-checksum-* values in versions.yaml for the pinned istio version.
	./scripts/update_istio_checksums.sh
