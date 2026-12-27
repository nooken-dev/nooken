# Office for Nooken

Visit a waterfront workplace with two furnished floors. Use the workstations, take the elevator to the studio, and rearrange the rooms in Builder.

![Illustrated cutaway of the two-floor waterfront Office](docs/media/office-poster.webp)

## Install and visit

Office requires **Nooken 1.8.0** or later. Run this command in a Linux or WSL terminal.

```sh
nooken plugin install office
```

You can also open **Settings → Integrations → Plugins → Install from ZIP…** and select [office.zip](office.zip). Enable **Office**, then open **Travel** with **T** and choose **Office**. The package has no sensitive permissions.

## Reception floor

Walk past the front desk to the shared workstations, or follow the glass partitions to the Tide and Cove offices and the boardroom.

![Reception desk and lobby compass](docs/media/office-lobby.webp "Reception")
![Open desks with working computers and linked chairs](docs/media/office-desk-pods.webp "Open workstations")
![Tide and Cove behind glass partitions](docs/media/office-private-office.webp "Private offices")
![Boardroom with a conference table, display, and whiteboard](docs/media/office-meeting.webp "Boardroom")
![Copier, filing cabinets, and a workbench for handling files](docs/media/office-copy-centre.webp "Copy centre")
![Kitchen counter, coffee station, and break table](docs/media/office-kitchenette.webp "Kitchenette")
![Washrooms with separate stalls beside the lobby](docs/media/office-washrooms.webp "Washrooms")

## Studio floor

Use an elevator by the lobby compass to ride upstairs. The studio has a project gallery and a shared table, with separate rooms for making, screening, reading, and taking a break.

![Elevator bank beside the lobby compass](docs/media/office-elevators.webp "Elevators")
![Project gallery, shared table, and studio workstations](docs/media/office-project-studio.webp "Project studio")
![Maker lab with a worktable, computer, and print station](docs/media/office-maker-lab.webp "Maker lab")
![Sofas facing the screening room display](docs/media/office-screening-room.webp "Screening room")
![Library shelves, reading desk, and seating](docs/media/office-library.webp "Library")
![Studio lounge with a sofa, side table, and wall display](docs/media/office-lounge.webp "Lounge")

## Move between floors and make them yours

The **Office** directory in Travel lets you jump to either lobby and set that floor's curtains. Open **Builder** with **B** and choose **Office** to place desks, partitions, chairs, elevators, and other pieces. Your furniture edits and curtain settings are saved per floor. Disabling the package returns you to the island and keeps the saved destination.

![Office directory with floor buttons and curtain controls](docs/media/office-directory.webp "Floor directory and curtains")
![Office furniture tiles in the Builder catalog](docs/media/office-builder.webp "Office collection in Builder")

## Build the package

Office uses the Nooken Rust SDK's location types. The Rust crate declares floors, spawn points, and elevator destinations and reads each floor's editable furnishing layout. Nooken loads the same ZIP through its standard plugin installer and runs the gameplay in the host.

From this directory, use Python 3 and Rust 1.94 or later.

```sh
python3 build.py /tmp/office.zip
```

- [Location definition](src/main.rs)
- [Reception furnishings](src/reception.json)
- [Studio furnishings](src/studio.json)
- [Package manifest](plugin.json)
- [Nooken Rust SDK](https://github.com/nooken-dev/plugin-sdk)
