Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class SleepTimerNative {
    [DllImport("powrprof.dll", SetLastError=true)]
    public static extern bool SetSuspendState(bool hibernate, bool forceCritical, bool disableWakeEvent);
    [DllImport("kernel32.dll")]
    public static extern uint SetThreadExecutionState(uint flags);
}
'@
[System.Windows.Forms.Application]::EnableVisualStyles()
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Таймер сна'
$form.ClientSize = New-Object System.Drawing.Size(440,340)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font('Segoe UI',10)

function Label($text,$x,$y,$w,$h) {
    $item = New-Object System.Windows.Forms.Label
    $item.Text=$text; $item.SetBounds($x,$y,$w,$h)
    $form.Controls.Add($item)
    return $item
}
$null = Label 'Через сколько выполнить действие?' 24 20 390 25
$hours = New-Object System.Windows.Forms.NumericUpDown
$hours.SetBounds(24,56,85,30); $hours.Minimum=0; $hours.Maximum=168
$form.Controls.Add($hours)
$null = Label 'ч.' 116 59 30 25
$minutes = New-Object System.Windows.Forms.NumericUpDown
$minutes.SetBounds(160,56,85,30); $minutes.Minimum=0; $minutes.Maximum=59; $minutes.Value=30
$form.Controls.Add($minutes)
$null = Label 'мин.' 252 59 70 25
$null = Label 'Действие по окончании:' 24 104 360 25
$action = New-Object System.Windows.Forms.ComboBox
$action.SetBounds(24,135,390,30); $action.DropDownStyle='DropDownList'
$action.Items.AddRange(@('Сон','Выключение')); $action.SelectedIndex=0
$form.Controls.Add($action)
$force = New-Object System.Windows.Forms.CheckBox
$force.Text='Принудительно закрыть программы'; $force.SetBounds(24,178,390,28)
$force.Enabled=$false
$form.Controls.Add($force)
$status = Label 'Таймер не запущен' 24 220 390 30
$status.Font = New-Object System.Drawing.Font('Segoe UI',13,[System.Drawing.FontStyle]::Bold)
$start = New-Object System.Windows.Forms.Button
$start.Text='Запустить'; $start.SetBounds(24,275,185,40)
$form.Controls.Add($start)
$cancel = New-Object System.Windows.Forms.Button
$cancel.Text='Отменить'; $cancel.SetBounds(229,275,185,40); $cancel.Enabled=$false
$form.Controls.Add($cancel)
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval=250
$script:deadline=$null
$script:chosenAction=0
$script:chosenForce=$false

function Stop-Countdown {
    $timer.Stop()
    $script:deadline=$null
    [void][SleepTimerNative]::SetThreadExecutionState(2147483648)
    $hours.Enabled=$true; $minutes.Enabled=$true; $action.Enabled=$true
    $force.Enabled=($action.SelectedIndex -eq 1)
    $start.Enabled=$true; $cancel.Enabled=$false
}
function Update-Countdown {
    $remaining=[Math]::Max(0,[Math]::Ceiling(($script:deadline-[DateTime]::UtcNow).TotalSeconds))
    $h=[Math]::Floor($remaining/3600)
    $m=[Math]::Floor(($remaining%3600)/60)
    $s=$remaining%60
    $status.Text=('{0}: {1:00}:{2:00}:{3:00}' -f $action.SelectedItem,[int]$h,[int]$m,[int]$s)
    if ($remaining -le 0) {
        Stop-Countdown
        try {
            if ($script:chosenAction -eq 0) {
                $status.Text='Переход в сон…'
                if (-not [SleepTimerNative]::SetSuspendState($false,$false,$false)) {
                    throw 'Windows не удалось перевести компьютер в сон. Проверьте поддержку сна в параметрах питания.'
                }
                $status.Text='Таймер завершён'
            } else {
                $status.Text='Выключение…'
                $arguments=@('/s','/t','0')
                if ($script:chosenForce) { $arguments += '/f' }
                & "$env:SystemRoot\System32\shutdown.exe" @arguments
                if ($LASTEXITCODE -ne 0) { throw "Windows не удалось выключить компьютер (код $LASTEXITCODE)." }
                $status.Text='Команда выключения отправлена'
            }
        } catch {
            $status.Text='Не удалось выполнить действие'
            [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Таймер сна','OK','Error')
        }
    }
}
$action.Add_SelectedIndexChanged({ $force.Enabled=($action.SelectedIndex -eq 1) })
$start.Add_Click({
    $seconds=([int]$hours.Value*3600)+([int]$minutes.Value*60)
    if ($seconds -le 0) {
        [void][System.Windows.Forms.MessageBox]::Show('Укажите время больше нуля.','Таймер сна')
        return
    }
    if ($action.SelectedIndex -eq 1 -and $force.Checked) {
        $answer=[System.Windows.Forms.MessageBox]::Show('Несохранённые данные в открытых программах могут быть потеряны. Запустить таймер с принудительным выключением?','Подтверждение','YesNo','Warning')
        if ($answer -ne 'Yes') { return }
    }
    $script:chosenAction=$action.SelectedIndex
    $script:chosenForce=$force.Checked
    $script:deadline=[DateTime]::UtcNow.AddSeconds($seconds)
    [void][SleepTimerNative]::SetThreadExecutionState(2147483649)
    $hours.Enabled=$false; $minutes.Enabled=$false; $action.Enabled=$false; $force.Enabled=$false
    $start.Enabled=$false; $cancel.Enabled=$true
    Update-Countdown
    $timer.Start()
})
$cancel.Add_Click({ Stop-Countdown; $status.Text='Таймер отменён' })
$timer.Add_Tick({ Update-Countdown })
$form.Add_FormClosing({
    param($sender,$eventArgs)
    if ($null -ne $script:deadline) {
        $answer=[System.Windows.Forms.MessageBox]::Show('Закрыть программу и отменить таймер?','Таймер сна','YesNo','Question')
        if ($answer -ne 'Yes') { $eventArgs.Cancel=$true; return }
    }
    Stop-Countdown
})
try { [void]$form.ShowDialog() }
finally { $timer.Dispose(); [void][SleepTimerNative]::SetThreadExecutionState(2147483648); $form.Dispose() }
