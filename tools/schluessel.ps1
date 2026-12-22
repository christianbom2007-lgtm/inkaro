# Erzeugt den festen Schlüssel, mit dem die Android-App unterschrieben wird.
# Nur mit demselben Schlüssel nimmt Android ein Update an, ohne die alte App
# zu entfernen. Der Schlüssel entsteht auf diesem Computer und wird von hier
# aus nirgendwohin geschickt.
#
# Aufruf in der Windows PowerShell:
#   irm https://raw.githubusercontent.com/christianbom2007-lgtm/inkaro/main/tools/schluessel.ps1 | iex

& {
    $ErrorActionPreference = 'Stop'
    $probe = $env:INKARO_PROBE
    $ordner = if ($probe) { $probe } else {
        Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Inkaro-Schluessel'
    }
    $datei = Join-Path $ordner 'inkaro.pfx'
    $notiz = Join-Path $ordner 'passwort.txt'

    if ((Test-Path $datei) -and (Test-Path $notiz)) {
        Write-Host "Es gibt schon einen Schlüssel in $ordner. Er wird weiter benutzt."
        $passwort = (Get-Content $notiz -Raw).Trim()
    } elseif (Test-Path $datei) {
        Write-Host "In $ordner liegt ein Schlüssel, aber passwort.txt fehlt. Es wurde nichts geändert."
        return
    } else {
        New-Item -ItemType Directory -Force $ordner | Out-Null
        $zeichen = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789'
        $zufall = [Security.Cryptography.RandomNumberGenerator]::Create()
        $passwort = ''
        while ($passwort.Length -lt 32) {
            $byte = New-Object byte[] 1
            $zufall.GetBytes($byte)
            # Zahlen über dem letzten vollen Durchgang würden manche Zeichen bevorzugen.
            if ($byte[0] -lt 256 - 256 % $zeichen.Length) {
                $passwort += $zeichen[$byte[0] % $zeichen.Length]
            }
        }
        $zertifikat = New-SelfSignedCertificate -Type Custom -Subject 'CN=Inkaro' `
            -FriendlyName 'inkaro' -KeyAlgorithm RSA -KeyLength 4096 `
            -HashAlgorithm SHA256 -KeyUsage DigitalSignature `
            -KeyExportPolicy Exportable -NotAfter (Get-Date).AddYears(40) `
            -CertStoreLocation 'Cert:\CurrentUser\My'
        try {
            $sicher = ConvertTo-SecureString $passwort -AsPlainText -Force
            Export-PfxCertificate -Cert $zertifikat -FilePath $datei -Password $sicher | Out-Null
            [IO.File]::WriteAllText($notiz, $passwort)
        } finally {
            # Der Schlüssel liegt danach nur noch in der Datei.
            Remove-Item "Cert:\CurrentUser\My\$($zertifikat.Thumbprint)" -DeleteKey
        }
        Write-Host "Der Schlüssel liegt jetzt in $ordner."
    }

    $inhalt = [Convert]::ToBase64String([IO.File]::ReadAllBytes($datei))
    if ($probe) {
        [IO.File]::WriteAllText((Join-Path $ordner 'inkaro.txt'), $inhalt)
        return
    }

    $seite = 'https://github.com/christianbom2007-lgtm/inkaro/settings/secrets/actions/new'
    foreach ($teil in @(@('KEY_JKS', $inhalt), @('KEY_PASSWORD', $passwort))) {
        Set-Clipboard $teil[1]
        Start-Process $seite
        Write-Host ''
        Write-Host "Im Browser öffnet sich GitHub. Dort eintragen:"
        Write-Host "  Name:    $($teil[0])"
        Write-Host '  Secret:  in das Feld klicken und Strg+V drücken'
        Write-Host '  Danach auf "Add secret" klicken.'
        Read-Host 'Wenn das erledigt ist, hier die Eingabetaste drücken' | Out-Null
    }
    Set-Clipboard ' '
    Write-Host ''
    Write-Host 'Fertig. Bitte den Ordner einmal sichern, zum Beispiel auf einem USB-Stick:'
    Write-Host "  $ordner"
    Write-Host 'Geht er verloren, muss die App noch einmal neu installiert werden.'
    Write-Host 'Niemandem schicken und nicht ins Repository legen.'
}
