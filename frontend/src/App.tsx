import { Navigate, Route, Routes } from 'react-router-dom'
import AppLayout from './layout/AppLayout'
import ChatPage from './pages/ChatPage'
import DashboardPage from './pages/DashboardPage'
import PlaceholderPage from './pages/PlaceholderPage'

export default function App() {
  return (
    <Routes>
      <Route element={<AppLayout />}>
        <Route index element={<Navigate to="/chat" replace />} />
        <Route path="/chat" element={<ChatPage />} />
        <Route path="/dashboard" element={<DashboardPage />} />

        <Route
          path="/opportunities"
          element={<PlaceholderPage title="Opportunities" />}
        />
        <Route
          path="/tenders"
          element={<PlaceholderPage title="Tenders" />}
        />
        <Route
          path="/pipeline"
          element={<PlaceholderPage title="Pipeline" />}
        />
        <Route
          path="/companies"
          element={<PlaceholderPage title="Companies" />}
        />
        <Route
          path="/contacts"
          element={<PlaceholderPage title="Contacts" />}
        />
        <Route
          path="/approvals"
          element={<PlaceholderPage title="Approvals" />}
        />
        <Route
          path="/reports"
          element={<PlaceholderPage title="Reports" />}
        />
      </Route>
    </Routes>
  )
}
