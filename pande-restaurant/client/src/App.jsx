import { useEffect, useState } from 'react';

const API = (import.meta.env.VITE_API_BASE_URL || 'http://localhost:4000/api').replace(/\/$/, '');

export default function App() {
  const [apiStatus, setApiStatus] = useState('checking');
  const [dbStatus, setDbStatus] = useState('checking');

  useEffect(() => {
    let active = true;
    fetch(`${API}/health`).then((r) => r.ok ? r.json() : Promise.reject())
      .then(() => { if (active) setApiStatus('online'); })
      .catch(() => { if (active) setApiStatus('offline'); });
    fetch(`${API}/ready`).then((r) => r.ok ? r.json() : Promise.reject())
      .then(() => { if (active) setDbStatus('configured'); })
      .catch(() => { if (active) setDbStatus('needs setup'); });
    return () => { active = false; };
  }, []);

  return (
    <main className="shell">
      <section className="hero">
        <div className="eyebrow">PANDE RESTAURANT · NEPAL</div>
        <h1>Smart dining.<br /><span>Made simple.</span></h1>
        <p>One connected platform for table QR ordering, kitchen operations and restaurant management.</p>
        <div className="health-grid">
          <div className="health-item"><span className={`indicator ${apiStatus}`} />API: {apiStatus}</div>
          <div className="health-item"><span className={`indicator ${dbStatus === 'configured' ? 'online' : 'offline'}`} />Database: {dbStatus}</div>
        </div>
        <div className="note">Deployment foundation is active. Customer ordering, staff dashboards, payment processing and WhatsApp automation are separate implementation milestones and are not represented as completed features.</div>
      </section>
    </main>
  );
}
