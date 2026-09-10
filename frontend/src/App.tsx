import { Navigate, Route, Routes } from 'react-router-dom'
import AppLayout from './layout/AppLayout'
import ChatPage from './pages/ChatPage'
import DashboardPage from './pages/DashboardPage'
import PlaceholderPage from './pages/PlaceholderPage'
import OpportunitiesPage from './pages/OpportunitiesPage'
import OpportunityPage from './pages/OpportunityPage'
import PipelinePage from './pages/PipelinePage'
import CompaniesPage from './pages/CompaniesPage'
import ApprovalsPage from './pages/ApprovalsPage'

export default function App() {
  return (
    <Routes>
      <Route element={<AppLayout />}>
        <Route index element={<Navigate to="/chat" replace />} />
        <Route path="/chat" element={<ChatPage />} />
        <Route path="/dashboard" element={<DashboardPage />} />

        <Route
          path="/opportunities"
          element={<OpportunitiesPage />}
        />
        <Route
          path="/opportunities/:id"
          element={<OpportunityPage />}
        />
        <Route
          path="/tenders"
          element={<PlaceholderPage title="Tenders" />}
        />
        <Route path="/pipeline" element={<PipelinePage />} />
        <Route path="/companies" element={<CompaniesPage />} />
        <Route
          path="/contacts"
          element={<PlaceholderPage title="Contacts" />}
        />
        <Route path="/approvals" element={<ApprovalsPage />} />
        <Route
          path="/reports"
          element={<PlaceholderPage title="Reports" />}
        />
      </Route>
    </Routes>
  )
}
