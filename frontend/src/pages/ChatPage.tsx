import { useEffect, useRef, useState } from 'react'
import type { FormEvent, KeyboardEvent } from 'react'
import { useSearchParams } from 'react-router-dom'
import { ArrowUp, Paperclip } from 'lucide-react'
import {
  getConversation,
  saveConversation,
} from '../features/chat/chatStorage'
import type { ChatMessage } from '../features/chat/chatStorage'

type ChatResponse = {
  session_id: string
  message: string
  detail?: string
}

const prompts = [
  'What should we focus on today?',
  'Review our highest-value opportunity',
  'What needs human approval?',
  'Show opportunities needing investigation',
]

const newSessionId = () => crypto.randomUUID()

export default function ChatPage() {
  const [searchParams, setSearchParams] = useSearchParams()

  const [messages, setMessages] = useState<ChatMessage[]>([])
  const [sessionId, setSessionId] = useState<string>(() => newSessionId())
  const [input, setInput] = useState('')
  const [isWorking, setIsWorking] = useState(false)
  const [workingSeconds, setWorkingSeconds] = useState(0)

  const endRef = useRef<HTMLDivElement>(null)

  const requestedSession = searchParams.get('session')
  const prefill = searchParams.get('prefill')

  useEffect(() => {
    if (!requestedSession) {
      setSessionId(newSessionId())
      setMessages([])
      setInput('')
      setIsWorking(false)
      return
    }

    const conversation = getConversation(requestedSession)

    if (conversation) {
      setSessionId(conversation.id)
      setMessages(conversation.messages)
      setInput('')
      setIsWorking(false)
    }
  }, [requestedSession])

  useEffect(() => {
    if (prefill) setInput(prefill)
  }, [prefill])

  useEffect(() => {
    endRef.current?.scrollIntoView({ behavior: 'smooth' })
  }, [messages, isWorking])

  useEffect(() => {
    if (!isWorking) {
      setWorkingSeconds(0)
      return
    }

    const timer = window.setInterval(() => {
      setWorkingSeconds((value) => value + 1)
    }, 1000)

    return () => window.clearInterval(timer)
  }, [isWorking])

  function persist(id: string, nextMessages: ChatMessage[]) {
    if (!nextMessages.length) return

    const firstUserMessage = nextMessages.find(
      (message) => message.role === 'user',
    )

    saveConversation({
      id,
      title:
        firstUserMessage?.content.slice(0, 58) ||
        'New conversation',
      messages: nextMessages,
      updatedAt: Date.now(),
    })
  }

  async function sendMessage(text: string) {
    const clean = text.trim()

    if (!clean || isWorking) return

    const nextMessages: ChatMessage[] = [
      ...messages,
      {
        role: 'user',
        content: clean,
      },
    ]

    setMessages(nextMessages)
    setInput('')
    setIsWorking(true)

    persist(sessionId, nextMessages)

    if (requestedSession !== sessionId) {
      setSearchParams(
        {
          session: sessionId,
        },
        { replace: true },
      )
    }

    try {
      const response = await fetch('/api/chat', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          session_id: sessionId,
          messages: nextMessages,
        }),
      })

      const data = (await response.json()) as ChatResponse

      if (!response.ok) {
        throw new Error(
          data.detail ||
            'Commander could not complete the request.',
        )
      }

      const finalSessionId = data.session_id || sessionId

      const finalMessages: ChatMessage[] = [
        ...nextMessages,
        {
          role: 'assistant',
          content: data.message,
        },
      ]

      setSessionId(finalSessionId)
      setMessages(finalMessages)

      persist(finalSessionId, finalMessages)

      if (finalSessionId !== sessionId) {
        setSearchParams(
          {
            session: finalSessionId,
          },
          { replace: true },
        )
      }
    } catch (error) {
      const failedMessages: ChatMessage[] = [
        ...nextMessages,
        {
          role: 'assistant',
          content:
            error instanceof Error
              ? `I couldn't complete that request. ${error.message}`
              : `I couldn't complete that request.`,
        },
      ]

      setMessages(failedMessages)
      persist(sessionId, failedMessages)
    } finally {
      setIsWorking(false)
    }
  }

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    void sendMessage(input)
  }

  function handleKeyDown(
    event: KeyboardEvent<HTMLTextAreaElement>,
  ) {
    if (event.key === 'Enter' && !event.shiftKey) {
      event.preventDefault()
      void sendMessage(input)
    }
  }

  return (
    <div className="chat-page">
      <div className="chat-scroll">
        {messages.length === 0 ? (
          <div className="chat-welcome">
            <div className="commander-mark">C</div>

            <h1>How can I help?</h1>

            <p>
              Ask about opportunities, buyers, tenders, pipeline,
              risks or the next commercial action.
            </p>

            <div className="prompt-grid">
              {prompts.map((prompt) => (
                <button
                  key={prompt}
                  className="prompt-card"
                  onClick={() => void sendMessage(prompt)}
                >
                  {prompt}
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="message-list">
            {messages.map((message, index) => (
              <div
                className={`chat-message ${message.role}`}
                key={`${message.role}-${index}`}
              >
                {message.role === 'assistant' && (
                  <div className="message-avatar">C</div>
                )}

                <div className="message-body">
                  {message.role === 'assistant' && (
                    <div className="message-author">
                      Commander
                    </div>
                  )}

                  <div className="message-text">
                    {message.content}
                  </div>
                </div>
              </div>
            ))}

            {isWorking && (
              <div className="chat-message assistant">
                <div className="message-avatar">C</div>

                <div className="message-body">
                  <div className="message-author">
                    Commander
                  </div>

                  <div className="working-state">
                    <span className="working-dot" />
                    Working

                    {workingSeconds >= 8 && (
                      <span className="working-detail">
                        · reviewing commercial context
                      </span>
                    )}
                  </div>
                </div>
              </div>
            )}

            <div ref={endRef} />
          </div>
        )}
      </div>

      <div className="composer-area">
        <form className="composer" onSubmit={submit}>
          <button
            type="button"
            className="composer-tool"
            aria-label="Attach"
          >
            <Paperclip size={18} />
          </button>

          <textarea
            rows={1}
            value={input}
            onChange={(event) => setInput(event.target.value)}
            onKeyDown={handleKeyDown}
            placeholder="Message Commander..."
            aria-label="Message Commander"
            disabled={isWorking}
          />

          <button
            type="submit"
            className="composer-send"
            aria-label="Send"
            disabled={!input.trim() || isWorking}
          >
            <ArrowUp size={18} strokeWidth={2.2} />
          </button>
        </form>

        <div className="composer-caption">
          AI recommendations are evidence-led. Human approval
          remains required for commercial actions.
        </div>
      </div>
    </div>
  )
}
