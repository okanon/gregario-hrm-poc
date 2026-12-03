# gregario-hrm-poc
HR gregario for your bike computer — relays heart rate from iPhone (AirHRM) to BLE cycling computers. macOS PoC

## Background

I measure heart rate with **AirPods Pro 3** and broadcast it over BLE with the
**AirHRM** app on my iPhone, so that my **iGPSports BSC100Max** bike computer
can display it like a regular heart rate strap.

Speed and cadence sensors (SPD70 / CAD70) connect to the BSC100Max directly
over BLE, so they never cause any trouble. Heart rate is different: the source
is the iPhone itself.

The BSC100Max is also paired with the same iPhone for the iGPSports app
(activity sync, settings). When AirHRM starts broadcasting from that iPhone,
the two connections conflict, and I was left with only two options:

- remove the BSC100Max pairing from the iPhone every time I ride, or
- give up on AirHRM.

The exact cause is not confirmed yet. The most likely explanation is that the
iPhone and the BSC100Max try to hold two BLE connections with opposite roles
between the same pair of devices (iPhone → BSC100Max for sync,
BSC100Max → iPhone for heart rate).

### Idea

Put a small relay in between, so that the iPhone and the BSC100Max never need
a second connection to each other:

```mermaid
flowchart LR
    subgraph iPhone
        A["AirHRM<br/><i>peripheral</i>"]
        S["iGPSPORT app<br/><i>central</i>"]
    end
    R["relay<br/><i>central&nbsp;│&nbsp;peripheral</i>"]
    C["BSC100Max"]

    A -->|"heart rate"| R
    R -->|"heart rate"| C
    S -.->|"sync (unchanged)"| C
```

The relay receives heart rate from the iPhone as a central, and passes it
through to the BSC100Max as a standard BLE heart rate sensor.

### This repository

Before building dedicated hardware, this PoC uses a Mac as the relay.
It contains two command-line tools:

| Tool | Description |
|---|---|
| `hrm-sim` | Broadcasts a **fixed** heart rate from the Mac as a standard BLE heart rate sensor. Used to verify that the bike computer accepts a custom-built sensor. |
| `hrm-relay` | Connects to AirHRM (or any BLE heart rate source) as a central, and relays **live** heart rate to the bike computer as a peripheral. |
