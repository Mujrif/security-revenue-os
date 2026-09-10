export type ChatMessage = {
  role: 'user' | 'assistant'
  content: string
}

export type ChatHistoryItem = {
  id: string
  title: string
  messages: ChatMessage[]
  updatedAt: number
}

const STORAGE_KEY = 'stm-chat-history'
const CHANGE_EVENT = 'stm-chat-history-changed'

export function readChatHistory(): ChatHistoryItem[] {
  try {
    const raw = localStorage.getItem(STORAGE_KEY)
    if (!raw) return []

    const data = JSON.parse(raw) as ChatHistoryItem[]

    return data
      .filter((item) => item?.id && Array.isArray(item.messages))
      .sort((a, b) => b.updatedAt - a.updatedAt)
  } catch {
    return []
  }
}

export function getConversation(id: string) {
  return readChatHistory().find((item) => item.id === id)
}

export function saveConversation(item: ChatHistoryItem) {
  const existing = readChatHistory().filter((x) => x.id !== item.id)

  const history = [item, ...existing]
    .sort((a, b) => b.updatedAt - a.updatedAt)
    .slice(0, 30)

  localStorage.setItem(STORAGE_KEY, JSON.stringify(history))
  window.dispatchEvent(new Event(CHANGE_EVENT))
}

export function chatHistoryChangeEvent() {
  return CHANGE_EVENT
}
