---
title: Build and release
author: Tatsumi Imada
date: 2026-07-19
category: Jekyll
layout: post
---

# App Designer source synchronization

The `.mlapp` file is the source of record. The matching `*_exported.m` file is a
review artifact and must contain equivalent code.

Verify every App before committing:

```matlab
addpath("src");
addpath("tests");
results = runtests("tests/OpenMebius2SourceSyncTest.m");
assertSuccess(results);
```

After editing and saving an App in App Designer, refresh the review artifact:

```matlab
addpath("tools");
synchronizeExportedSource("OpenMebius2");
```

Synchronization is intentionally one-way from `.mlapp` to `*_exported.m`.
Do not copy exported source back into `.mlapp`: exported source includes
generated regions whose formatting is not the App Designer component model.
Reverse replacement can make an App open as modified and can lose edits in
read-only generated methods.

# Test profiles

```matlab
addpath("tests");
runTestProfile("fast");
runTestProfile("domain");
runTestProfile("numerical");
runTestProfile("integration");
```

`fast` is required for each pull request. `domain` covers application and
repository behavior. `numerical` includes characterization data. `integration`
opens App Designer workflows and is run manually. `runAllTests()` executes all
profiles with coverage when used by the release workflow.

# Build validation

`BuildMyApp` resolves all paths relative to its own source file, so it can be
called from any current directory. A compiler-free validation returns the exact
build plan:

```matlab
addpath("src");
planResult = BuildMyApp( ...
    ValidateOnly = true, ...
    RunFastTests = false, ...
    VerifySourceSync = true);
disp(planResult.Plan);
```

# Standalone application and installer

MATLAB Compiler is required. By default the build runs the fast profile, checks
App source synchronization, compiles the standalone application, and creates an
installer.

On Windows, the installer also carries required native Runtime compatibility
files beside the application executable. This includes the proxy credential
API needed by the R2026a agent client when a minimal MATLAB Runtime install
omits that transitive dependency.

```matlab
addpath("src");
result = BuildMyApp();
```

On Windows with MATLAB R2026b, configure a supported OpenJDK before building
from the MATLAB desktop. In a Java-free desktop session, even `addpath(pwd)`
can fail with `invalid vector subscript`. MATLAB Compiler changes the search
path while reading the entry-point signature, which can instead report
`Unable to determine function name or input/output argument count` for a valid
`.mlapp` file. `BuildMyApp` checks this environment before changing the path
and reports `OpenMebius2:Build:DesktopJavaUnavailable` with setup instructions.

Install [MATLAB Support for OpenJDK](https://www.mathworks.com/matlab-openjdk),
or use [`jenv`](https://www.mathworks.com/help/matlab/ref/jenv.html) to select an
existing [supported OpenJDK](https://www.mathworks.com/support/requirements/openjdk.html).
After configuration, restart MATLAB and verify `usejava("jvm")` returns `true`
before calling `BuildMyApp`. A session that has already encountered the internal
exception may remain unable to load Java until it is restarted.

Non-interactive builds do not encounter this desktop issue and can run without
Java. From the repository root in PowerShell:

```powershell
matlab -batch "addpath('src'); BuildMyApp"
```

Default outputs are:

```text
build/openmebius2/     standalone build
installer/             platform installer
```

Use `OutputDirectory`, `InstallerDirectory`, or `CreateInstaller=false` for a
local build variant. Do not disable `RunFastTests` or `VerifySourceSync` for a
release build.

# Java in deployed applications

Starting with R2026b, MATLAB Runtime does not include Java. Batch ID generation
uses native MATLAB code, so adding, duplicating, and inheriting batches does
not require Java. Existing batch IDs and the `bat_` plus 32 hexadecimal digit
format remain compatible. Rebuild and reinstall the application to replace
older binaries that used `java.util.UUID` for this operation.

For other functionality that requires Java, configure the target Runtime
using its own `bin/matlab_jenv` command and restart the application. A Java
path selected on the build machine is not bundled with the installer. See
[Configure MATLAB Runtime to use Java](https://www.mathworks.com/help/compiler/configure-matlab-runtime-to-use-java.html).

Verify batch behavior without Java before packaging:

```powershell
matlab -nojvm -batch "addpath('src'); addpath('tests'); assert(~usejava('jvm')); results = runtests({'tests/BatchIdentityTest.m','tests/BatchCollectionTest.m','tests/BatchJsonRepositoryTest.m'}); assertSuccess(results)"
```

# Release handoff

N3 release verification must run all test profiles, confirm `.mlapp` source
synchronization, create the platform package, and inspect reproducibility
metadata in a newly generated result manifest. The application version returned
by `System.getCurrentVersion()` must match the release tag before packaging.
