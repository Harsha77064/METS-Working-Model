import { useEffect, useState } from 'react'
import { savedProfile, setSignedOutHandler, signOut, type Profile } from '@mets/api-client'
import { SignIn } from './features/auth/SignIn'
import { Shell } from './layouts/Shell'

function App() {
  const [profile, setProfile] = useState<Profile | null>(savedProfile)
  useEffect(() => setSignedOutHandler(() => setProfile(null)), [])
  if (!profile) return <SignIn onSignIn={setProfile}/>
  return <Shell profile={profile} onSignOut={async () => { await signOut(); setProfile(null) }}/>
}

export default App
