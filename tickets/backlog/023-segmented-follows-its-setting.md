# T-023: Settings choices follow a change from elsewhere

- **Priority**: P2
- **Importance**: Low
- **Complexity**: S (small)
- **Depends on**: T-004

## Goal
After a click on a `Segmented` choice, the control still follows its setting.

## Tasks
- [ ] `Segmented.select` writes `value`, which ends the owner's binding: a later change by an agent, an import or the code does not show in the open Settings.

## Done when
- [ ] A QML test clicks a choice, changes the setting in code and sees the control follow.

## Log
