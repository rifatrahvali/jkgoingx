<div align="center">
  <img src="docs/images/icon.png" alt="JKGoingX Icon" width="110" />
  <h1>JKGoing</h1>
  <p><strong>Just Keep Going — Track your time on every task.</strong></p>

  <p>
    <img src="https://img.shields.io/badge/Flutter-Cross%20Platform-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
    <img src="https://img.shields.io/badge/Platforms-6-orange?style=for-the-badge" alt="6 Platforms" />
    <img src="https://img.shields.io/badge/Offline-100%25%20Local-success?style=for-the-badge" alt="Offline" />
  </p>
</div>

---

## ✨ What is JKGoingX?

JKGoingX is a simple time tracker app.
You add a task, press **Start**, and see your total time.
Your data stays on your device. You do not need the internet.

---

## 🚀 Features

- **⏱️ Easy Timer:** Start and stop your task with one click.
- **📊 Total Time:** See how much time you spend on each task.
- **🗂️ Topics:** Group your tasks by topic (for example: Drawing, Reading, Coding).
- **📝 Work History:** See all your past sessions and edit them anytime.
- **✅ Active & Done:** Keep your active tasks and finished tasks separate.
- **🌗 Light & Dark Mode:** Looks clean in both light and dark themes.
- **🔒 Offline First:** No account, no cloud, no tracking. Everything stays on your device.

---

## 📱 Mobile Screenshots (Light Mode)

<table>
  <tr>
    <td align="center" width="25%">
      <img src="docs/images/mobile-active.png" alt="Active Tasks" width="200" /><br />
      <sub><b>Active Tasks</b></sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/images/mobile-detail.png" alt="Task Detail" width="200" /><br />
      <sub><b>Task Detail & History</b></sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/images/mobile-new-task.jpg" alt="New Task" width="200" /><br />
      <sub><b>Add New Task</b></sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/images/mobile-completed.png" alt="Completed Tasks" width="200" /><br />
      <sub><b>Completed Tasks</b></sub>
    </td>
  </tr>
</table>

---

## 💻 Desktop Screenshots (Dark Mode)

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/images/desktop-active.png" alt="Desktop Active Tasks" width="300" /><br />
      <sub><b>Task List</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/desktop-detail.jpg" alt="Desktop Task Detail" width="300" /><br />
      <sub><b>Total Time & History</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/desktop-new-task.jpg" alt="Desktop New Task" width="300" /><br />
      <sub><b>Create a Task</b></sub>
    </td>
  </tr>
</table>

---

## 🌍 6 Platforms, 1 Codebase

JKGoingX works on 6 platforms with Flutter:

| Mobile | Desktop | Web |
| :--- | :--- | :--- |
| 📱 **iOS** | 🍎 **macOS** | 🌐 **Web Browser** |
| 🤖 **Android** | 🪟 **Windows** | |
| | 🐧 **Linux** | |

---

## 🛠️ How to Run

1. **Clone the project:**
   ```bash
   git clone https://github.com/rifatrahvali/jkgoingx.git
   cd jkgoingx
   ```

2. **Get packages:**
   ```bash
   flutter pub get
   ```

3. **Start the app:**
   ```bash
   flutter run
   ```

---

## 🧪 Build & Test

```bash
# Analyze and run unit/widget tests
flutter analyze
flutter test

# End-to-end smoke test (integration_test)
flutter test integration_test

# Debug builds per platform (each on a matching host)
flutter build macos --debug
flutter build web --debug
flutter build ios --simulator --debug
flutter build apk --debug        # needs Android SDK
flutter build linux --debug      # Linux host only
flutter build windows --debug    # Windows host only

# Regenerate Drift code after editing lib/data/tables.dart
dart run build_runner build
```

---

<div align="center">
  <p>Made with ❤️ using Flutter</p>
</div>
