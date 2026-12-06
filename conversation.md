# Conversation: GitOps for image-mode VM fleets (Argo CD + Flight Control)

Dates: Dec 2-3, 2026. Participants: Raffaele Spazzoli (you) and the image mode fleet management assistant.
Internal tool output and background steps are left out; only the messages exchanged are included.

---

## You (Dec 2, 9:06 AM)

I'd like to discuss a gitops driven approach to manage a fleet of image mode VMs. this approach should support all the common day1 (lifecycle: provision/unprovision) and day2 (management: upgrade os, add/remove disk, network etc.).
The tools I am thinking of using are argocd and https://github.com/flightctl/flightctl targeting an OpenShift virtualization deployment.

I'd like first to discuss the feasibility of this idea

## Assistant

Good topic. I'm checking the current Flight Control docs so my feasibility take is based on what it supports today.

**Short answer: feasible, with one important design point.** Flight Control manages what runs inside the guest OS, and the VM hardware lives in OpenShift Virtualization. Argo CD can drive both sides, but you have to split responsibilities deliberately.

**What each layer owns**
- **KubeVirt/OpenShift Virtualization** (reconciled by Argo CD from Git) owns the VM object: provisioning and unprovisioning, CPU and memory, disks (DataVolumes/PVCs), NICs and NADs, and the cloud-init enrollment secret. Day-1 lifecycle is simply creating or deleting `VirtualMachine` manifests.
- **Flight Control** owns the guest: the bootc OS image version, OS config files, systemd units, and Podman/Quadlet apps, with fleets, device templates, rollout policies and disruption budgets. It has transactional bootc updates with Greenboot rollback. The docs have a specific OpenShift Virtualization path: a qcow2 container disk built with bootc-image-builder, plus late-binding enrollment through cloud-init.
- **Argo CD** syncs both: the KubeVirt manifests, and the Flight Control `Fleet` resources (and ideally `ImageBuild`/`ImageExport`). I don't think there's a Flight Control operator or CRDs, because its API is its own REST API, not Kubernetes resources. So you'd use a small sync mechanism, such as an Argo CD PostSync hook or a Job running `flightctl apply -f`, or a CI job that does the same. Flight Control also has its own Git-based config sources, so you can use those for some guest config.

**Day-2 mapping**
- OS upgrade: change the image tag in the Fleet template in Git, then a staged rollout with a disruption budget and rollback. This is the strongest fit.
- Guest config and apps: Fleet template, same path.
- Add or remove a disk or NIC: edit the VM spec in Git. Hot-plug depends on your KubeVirt version and bus type, and otherwise needs a VM restart. The guest side (mounts, interface config) would then come from the Fleet template, so the two changes need ordering.
- Unprovision: delete the VM through Argo CD, and decommission the device in Flight Control so it doesn't linger as an orphan. That needs a hook or a finalizer-style job, and it's a gap you'd have to fill.

**Main risks and gaps**
- There are two sources of truth for one machine, and no built-in link between a VM and its Flight Control device. You'd need a naming and labeling convention, for example a label on the VM that matches the device labels used for fleet selection.
- Image boot is only for first provisioning. Upgrading the qcow2 container disk doesn't upgrade existing VMs. Day-2 OS updates go through bootc, so the disk image should only matter for new VMs.
- Coordinating VM-level changes with the Flight Control rollout (for example, don't roll hardware changes during an OS rollout) has no native mechanism.
- It's a younger project, so I'd check its maturity, supported versions, and whether you use the upstream or the Red Hat-supported build.

If you want, I can sketch a repo layout and an Argo CD ApplicationSet design next. Before that, a few things would help me: how many VMs you expect, whether you run a hub cluster with ACM, and whether you want one Flight Control instance per cluster or a central one.

---

## You (Dec 2, 9:10 AM)

please expand on what Imagebuild and imageexport do, or point me to the docs
what are the flightctl api that need to be synced between argocd and flightctl
what are the flightctl api that do not need to be synced
if flightctl has api that cannot be driven by argocd, what is the gitops solution in this case

## Assistant

Looking at the Flight Control docs and API resource list now.

**One finding changes the design:** Flight Control already has its own GitOps loop. A `ResourceSync` polls a Git repository path (or receives a webhook) and creates or updates the `Fleet` objects defined there. The README says it syncs "Fleet/Device resources", while the API reference only mentions fleets. So Argo CD doesn't need to sync Fleets into Flight Control.

**ImageBuild and ImageExport**
- `ImageBuild` (alpha, `v1alpha1`) builds a bootc OS container image with the Flight Control agent embedded, and pushes it to a registry. You give it a source bootc image (for example `centos-bootc:stream9`) and a destination. It generates the Containerfile, runs podman, and pushes the result. `binding` is `early` (enrollment certificate baked in) or `late` (injected by cloud-init at provisioning, which OpenShift Virtualization needs). It can also produce an SBOM. Status ends with `imageReference`.
- `ImageExport` converts a completed ImageBuild into a disk image (qcow2, vmdk, iso) with `bootc-image-builder`, and pushes it to the same destination. For OpenShift Virtualization you'd still wrap the qcow2 as a container disk, which the docs describe as a manual build and upload step.
- Both only work with OCI `Repository` resources, and both are optional. Your CI pipeline (Tekton, OpenShift Builds) can do the same job.
- Docs: [Managing Image Builds and Exports](https://github.com/flightctl/flightctl/blob/main/docs/user/using/managing-image-builds.md), [Building OS Images](https://github.com/flightctl/flightctl/blob/main/docs/user/building/building-images.md) (the OpenShift Virtualization section is there), and [API resources](https://github.com/flightctl/flightctl/blob/main/docs/user/references/api-resources.md).

**Flight Control resources and where they should come from**
- **Declare in Git:**
  - `Fleet` (selector, device template with OS image, config, apps, rollout policy). This is your main day-2 lever, delivered by `ResourceSync`.
  - `Repository` (Git and OCI sources) and `ResourceSync` itself. These are the bootstrap objects that tell Flight Control where to look.
  - Optionally `ImageBuild`/`ImageExport`, and `LabelSyncMapping`, `AuthProvider` and `Organization` if you use them.
- **Don't sync (runtime or system-generated):** `Device` (created when an enrollment request is approved; the fleet owns its spec), `EnrollmentRequest`, `TemplateVersion` (a snapshot Flight Control makes on every template change), `CertificateSigningRequest`, and `Event`.

**What Argo CD can't drive**
Flight Control's API is Kubernetes-like but isn't CRDs, so Argo CD can't apply these objects directly. The pattern I'd use:
1. Argo CD owns the Kubernetes side: the Flight Control Helm deployment, the VMs, and the secrets. It also runs one bootstrap Job, as a PostSync hook, that runs `flightctl apply` for the `Repository` and `ResourceSync` objects. That's a small set that rarely changes.
2. `ResourceSync` takes it from there, so Fleets change by pull request. The Fleet repo stays outside Argo CD's view.
3. For anything `ResourceSync` doesn't cover, such as `ImageBuild`, you can extend that hook with a Git-driven `flightctl apply -f` Job, or run it from CI.
4. Approving enrollment is the remaining manual step. I couldn't confirm an auto-approval option in the docs, so that needs checking before you rely on a fully hands-off provision flow. The CLI has `flightctl approve`, so a Job could do it for VMs you've just created.

Want me to dig into enrollment auto-approval and draft the repo layout and Argo CD ApplicationSet next?

---

## You (Dec 2, 9:16 AM)

present a possible folder structure to drive the configuration of a VM. Let's assume we want to be able to manage the OS version, some OS level configuration enforced by organization (for example a security agent and a log forwarder) and a owner specific configuration (typically this will be the app that the owner wants to deploy). for now let's use quadlets as our preferred deployment methods for tools

## Assistant

One constraint shapes the layout: a Flight Control device belongs to at most one fleet. You can't stack an "organization fleet" and an "owner fleet" on the same VM. So the layers have to be composed in Git before they reach Flight Control. I'd use Kustomize to render one `Fleet` per owner and app from a shared base. These are my own design suggestions, not an official layout.

```
vm-fleet-config/
├── platform/                       # owned by platform/security team (CODEOWNERS)
│   ├── os-image/
│   │   ├── Containerfile           # bootc image: agent, security agent, log forwarder
│   │   ├── usr/share/containers/systemd/
│   │   │   ├── security-agent.container
│   │   │   └── log-forwarder.container
│   │   └── VERSION                 # drives the image tag (e.g. 2026.12.1)
│   ├── flightctl-bootstrap/        # applied once by an Argo CD PostSync Job
│   │   ├── repository-fleet-config.yaml   # Repository -> this Git repo
│   │   ├── repository-registry.yaml       # OCI Repository (images/secrets)
│   │   └── resourcesync.yaml              # path: fleets/rendered/
│   └── base/
│       ├── fleet-base.yaml         # Fleet skeleton: os.image, rollout policy,
│       │                           # disruption budget, org-mandated config
│       └── org-config/             # files and apps enforced on every VM
│           ├── log-forwarder.conf
│           └── security-agent.env
├── owners/                         # owned by each team (CODEOWNERS per folder)
│   ├── team-payments/
│   │   ├── payments-api/           # one directory = one fleet
│   │   │   ├── kustomization.yaml  # base + overlay
│   │   │   ├── fleet-patch.yaml    # selector labels, owner apps, env vars
│   │   │   └── quadlets/
│   │   │       ├── payments-api.container
│   │   │       └── payments-api.env
│   │   └── payments-worker/...
│   └── team-search/...
├── vms/                            # Argo CD side: OpenShift Virtualization
│   ├── appset.yaml                 # ApplicationSet, one app per VM group
│   └── team-payments/payments-api/
│       ├── vm.yaml                 # KubeVirt VM + DataVolumes + NADs
│       └── enrollment-secret.yaml  # cloud-init (late binding), via ESO/sealed secret
├── fleets/rendered/                # CI output, what ResourceSync reads
│   └── team-payments-payments-api.yaml
└── ci/
    ├── render.sh                   # kustomize build owners/* -> fleets/rendered/
    └── policy/                     # conftest rules (below)
```

**How the three requirements map**
- **OS version.** The bootc image is built from `platform/os-image` by CI (or by `ImageBuild`). The Fleet template pins `spec.template.spec.os.image`. A platform-only PR bumps the tag in `fleet-base.yaml`, and the staged rollout with its disruption budget does the rest.
- **Organization-enforced config.** Put the security agent and log forwarder Quadlets inside the image, under `/usr/share/containers/systemd`. That makes them read-only and not removable by owners, and it's the strongest guarantee. Site-specific parts (a collector endpoint, a token) go in as template config from `base/org-config`.
- **Owner-specific config.** Each owner's Quadlets and env files live in their own folder. The Fleet patch adds them as an `applications` entry with a Quadlet type, and the Flight Control docs I looked at cover Podman and Quadlet apps. I haven't verified the exact application schema, so I'd check it against the version you deploy.

**Keeping owners from removing the baseline.** Owners can edit their own fleet YAML, so enforce it in two places. CODEOWNERS limits each owner to `owners/<team>/`, and the CI policy step (conftest) fails any rendered fleet missing the base OS image, org config, or rollout policy. Owners then only ever change a patch and their Quadlets.

**Two flows, one repo**
- The Argo CD flow takes `vms/`: VM hardware, disks, NICs, and the enrollment secret.
- The `ResourceSync` flow takes `fleets/rendered/`: guest OS, config, and apps.
- A shared label such as `owner=team-payments, app=payments-api` on both the VM and the fleet selector links them. A new VM then joins its fleet automatically after enrollment.

Want me to write out a concrete example of `fleet-base.yaml`, an owner patch, and the conftest rules next?

---

## You (Dec 2, 9:20 AM)

please populate the folder structure you have described above in this folder /home/rspazzol/git/image-mode-fleet (in my laptop, not the grok bot sandbox). add another owner and another team

## Assistant

On it. I'll create the folder structure on your laptop with a second team and owner added.

The scaffold is built and copied to your laptop. I'm unpacking it into the repo folder and rendering the fleets now.

The structure is now in `/home/rspazzol/git/image-mode-fleet` on your laptop. I ran `git init` there, but nothing is committed. I rendered the fleets and checked that a VM directory builds with `kustomize`, but I didn't test any of it against a live Flight Control or Argo CD.

I added a second team, `team-search`, and a second app for each team, so there are four owner apps:
- `team-payments`: `payments-api` and `payments-worker`
- `team-search`: `search-api` and `search-indexer`

Each app has an owner folder (`owners/<team>/<app>/`) and a VM folder (`vms/<team>/<app>/`). `ci/render.sh` builds one Fleet per app into `fleets/rendered/`, and I ran it, so those four files exist. The rendered fleet combines the shared base (OS image, organization config, rollout policy) with that owner's Quadlets inlined.

The rest follows the layout from before:
- **Platform:** the bootc `Containerfile` with the security agent and log forwarder Quadlets baked in, and the shared base fleet.
- **Bootstrap:** the Flight Control `Repository` and `ResourceSync` objects, plus the Argo CD hook Job that applies them.
- **Argo CD:** `vms/appset.yaml`, an ApplicationSet that creates one Argo CD app per VM directory, plus the bootstrap app.
- **Guardrails:** `CODEOWNERS`, the conftest policy in `ci/policy/fleet.rego`, and a `README.md`.

Every image reference and URL is a placeholder (`quay.io/example-org`, `registry.example.com`, `github.com/example-org/...`). Search for `TODO` to find what to fill in. Three things to check against your Flight Control version are the Quadlet application type (`appType: quadlet`), the `ResourceSync` fields, and how the VM's enrollment config sets the `owner` and `app` labels on the device. The enrollment secret files are placeholders with no real material.

I can run `conftest` or a first commit next if you'd like. I can also add a flow for bumping the OS version.

---

## You (Dec 2, 9:23 AM)

what does confttest do?

## Assistant

`conftest` is a command-line tool that tests structured config files (YAML, JSON, HCL and others) against policies written in Rego, the language of Open Policy Agent. You write rules that say what's not allowed, and it exits non-zero if any file breaks one, which makes it easy to use as a CI gate.

In this repo, `conftest test fleets/rendered/ -p ci/policy` checks each rendered Fleet against `ci/policy/fleet.rego`. A Fleet fails if:
- its OS image isn't from the organization's image repository
- the `org-config` item is missing
- it has no disruption budget
- its selector has no `owner` label

That's how the organization baseline is enforced even though owners edit their own fleet files. The rules are examples, so adjust them to your real policy.

It isn't installed on your laptop yet. You can get it from the [conftest releases page](https://github.com/open-policy-agent/conftest/releases). I can install it and run the check if you'd like.

---

## You (Dec 2, 9:55 AM)

the main problem that I see with this layout is that fleetctl is designed to run a fleet of devices all configured the same. while the VM use case is more like a set of pets all coming from the same base image.
I don't see really a way to reconcile this gap short of just creating many fleets of one, like you have in the example.

## Assistant

I agree the gap is real, but it's smaller than "fleets of one", and it depends on how different the VMs are. In my example each app had one VM, so it looked like a fleet of one by accident. The layout would let an app with several identical VMs share one fleet.

**Ways to cover the pet-like cases**
- **Per-VM values inside a shared fleet.** Fleet templates can use Go templates over each device's labels and name, so one fleet can render a different hostname, environment file or app setting per VM. You'd set the labels at enrollment through the VM's cloud-init, or let a dynamic label mapping derive them. If the VMs differ only by a few values, this keeps one fleet.
- **Fleet of one for true pets**, selected by a label like `vm=payments-api-01`. This works, and it's more robust than it sounds. Device names are generated at enrollment, so you can't predict them and declare a Device in Git ahead of time. A label selector doesn't have that problem. The duplication stays generated, because Kustomize builds each fleet from the shared base plus a small per-VM values file, so nobody hand-writes four copies.
- **Declaring individual Devices in Git** is the obvious alternative, but the unpredictable names make it awkward. The README says `ResourceSync` can sync "Fleet/Device resources", but I haven't confirmed how that works for devices.

**The real cost of many small fleets**
- Rollout policy (batches, disruption budget, success thresholds) applies per fleet. With fleets of one, an OS update isn't staged or throttled across VMs by Flight Control.
- You'd have to rebuild that staging in Git, for example with a canary group of fleets that you update first and a promotion PR for the rest.
- Flight Control's main value (a template with staged rollout) mostly disappears for those VMs, leaving you with its enrollment, update agent, rollback and status reporting.

**What I'd do**
A hybrid: group VMs into fleets by role and environment, use templated per-VM values for small differences, and keep a fleet of one only for the few real pets. Most of what matters for pets is a shared base image plus the same organization config on every VM, which this keeps either way.

If your VMs are mostly unique pets with almost no shared rollout needs, a fleet of one per VM gets little benefit from Flight Control, and a different tool might fit better, such as Ansible or AAP for config plus bootc for OS updates.

How many VMs per app do you expect, and do you need staged OS rollouts across them?

---

## You (Dec 2, 9:58 AM)

would using this tool make things better? https://github.com/containers/fetchit
the idea could be: let fleetctl manage all the VMs as if they were in the same fleet, adding on the org-level configuration
and let fetchit apply the owner level configuration

## Assistant

Checking the fetchit repo to see what it does and whether it's still maintained.

Yes, it would fix the main problem you raised, and I think the idea is sound. I'd also try a simpler variant before adding a second tool.

**What fetchit is**
It runs as a container on each host, with the Podman socket mounted. It polls Git on a schedule and applies Quadlet bundles, kube YAML and files on that host, with optional cleanup and rollback. Each host has its own `config.yaml` saying which repo, branch and path to follow. That per-host config is the property that suits pets coming from one base image. Source: the [fetchit README](https://github.com/containers/fetchit).

**How your split would work**
- One Flight Control fleet (or a few) holds every VM and manages the OS image, the organization Quadlets and the fleet-wide rollout policy. That brings back staged OS rollouts across all VMs, which fleets of one lose.
- The fleet template also delivers fetchit and its `config.yaml`. The config is templated from each device's labels, so a VM labeled `owner=team-search, app=search-api` gets `targetPath: owners/team-search/search-api`. Flight Control's templates can read device labels, though I haven't tested that in a fetchit config.
- Owners push to their own path, or their own repo, and their VM picks it up within minutes. You also drop the per-app fleet and the render and CI step on the owner side.

**What gets worse**
- Flight Control can't see the owner apps that fetchit runs, so their health doesn't appear in device status, doesn't gate a rollout, and doesn't trigger rollback. You'd need Greenboot checks or fetchit's status endpoint.
- Two reconcilers share one host, so keep their file paths strictly separate.
- fetchit needs Podman 5.7 or newer in the 5.x line, and says Podman 6 isn't supported for Quadlets. Check that your base image has that. I haven't checked how actively fetchit is released or whether anyone supports it commercially, so look at that before betting production on it.

**A simpler variant to try first**
Flight Control can already deliver files from a Git repo to a device. If the fleet template's Git config path can use device labels, for example `/owners/{{ owner }}/{{ app }}`, and a lifecycle hook runs `systemctl daemon-reload` after updates, the owner's Quadlets arrive through Flight Control itself. That gives you one fleet, per-VM owner config, and no second agent. I haven't confirmed that the Git path accepts templates, so a short prototype would settle it.

My suggestion is to test the label-templated Git path first, and use fetchit only if you need owners to deploy on their own cadence outside Flight Control's rollout, or if the Git path doesn't template. I can prototype either one in the repo if you'd like.

---

## You (Dec 2, 10:37 AM)

ok, then can you reorganize the folders to reflect your second suggestions

## Assistant

On it. I'm reworking the repo to a single fleet that pulls each VM's owner config from Git by device labels, and dropping the per-app fleets and the render step.

The repo at `/home/rspazzol/git/image-mode-fleet` now follows the single-fleet design. The layout check (`ci/check-layout.sh`) and `kustomize build` on each VM folder pass. I haven't run `conftest` or tested any of it against Flight Control.

**What changed**
- `fleets/vm-fleet.yaml` is the only Fleet, and the `ResourceSync` now reads `/fleets`. It selects VMs by the label `fleet=vm-fleet`.
- It delivers two config items. The first is `org-config` (from `platform/org-config/`, the same on every VM). The second is `owner-config`, whose Git path is built from each VM's `owner` and `app` labels, so a VM only gets its own folder under `owners/`.
- The `afterUpdating` hook runs the new `platform/os-image/usr/libexec/org/apply-quadlets.sh`. It reloads systemd and restarts the owner Quadlet services after each update. The script is baked into the OS image.
- Owner folders now hold their Quadlet files directly, for example `owners/team-search/search-api/search-api.container`. Their env file path points at `/etc/containers/systemd/`, where the files land.
- The VM manifests carry a `fleet: vm-fleet` label too.
- I removed `fleets/rendered/`, the per-app Kustomize patches and the render scripts. The new `ci/check-layout.sh` checks that each owner folder has a matching VM folder and doesn't shadow an organization unit.

**Two caveats**
- Flight Control freezes the Git branch to a commit when it creates a new template version. Any owner commit to `main` therefore starts a rollout across the whole fleet, under its rollout policy. Pinning to tags for the platform parts would reduce that.
- I couldn't confirm two schema details from the docs, and both are marked `TODO` in `fleets/vm-fleet.yaml`. One is whether the Git path accepts label templates. The other is the exact `hooks` format. Those two are what the single-fleet design depends on, so a quick test against a real Flight Control instance is the next step.

The README explains the design and the day-to-day changes. Want me to commit this as a first commit on a branch?

---

## You (Dec 3, 9:47 AM)

Create a public template of yourself that I can share with somebody else

## Assistant

On it. I'm loading the template export steps now.

(While working on this, I saved a short bot-only skill called "getting-started" for the template flow. No template was published.)

---

## You (Dec 3, 9:47 AM)

no I wanted a copy of the conversation so far
