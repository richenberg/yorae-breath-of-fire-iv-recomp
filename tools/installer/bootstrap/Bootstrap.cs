// BoF4-Installer.exe: the one file a player downloads (GitHub Releases).
// It fetches this project's source (code only, nothing of the game) from
// GitHub into %LOCALAPPDATA%\BoF4Recomp\source, then opens the installer
// window (tools\installer\install.ps1) from there. A source folder from an
// earlier run is updated in place, so the tools, the extracted disc and the
// build it holds are reused.
//
// Built by build.bat with the repository the release belongs to:
//   build.bat owner/repo [branch]
using System;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Threading.Tasks;
using System.Windows.Forms;

static class Bootstrap {
	// Set by build.bat.
	const string Repo = "@REPO@";
	const string Branch = "@BRANCH@";

	static readonly bool PT = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "pt";
	static string T(string pt, string en) { return PT ? pt : en; }

	static Form form;
	static Label status;
	static ProgressBar bar;

	[STAThread]
	static void Main() {
		Application.EnableVisualStyles();
		form = new Form {
			Text = "Breath of Fire IV",
			ClientSize = new Size(460, 150),
			FormBorderStyle = FormBorderStyle.FixedSingle,
			MaximizeBox = false,
			StartPosition = FormStartPosition.CenterScreen,
			BackColor = Color.FromArgb(22, 24, 31),
			ForeColor = Color.FromArgb(232, 228, 216),
			Font = new Font("Segoe UI", 9.5f),
			Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath),
		};
		var title = new Label {
			Text = "Breath of Fire IV",
			Font = new Font("Segoe UI Semibold", 16f),
			AutoSize = true,
			Location = new Point(20, 16),
		};
		status = new Label {
			Text = T("Baixando os arquivos do instalador...", "Downloading the installer's files..."),
			ForeColor = Color.FromArgb(214, 170, 80),
			AutoSize = true,
			Location = new Point(22, 60),
		};
		bar = new ProgressBar { Location = new Point(22, 92), Size = new Size(416, 14), Maximum = 100 };
		form.Controls.Add(title);
		form.Controls.Add(status);
		form.Controls.Add(bar);
		form.Shown += async (s, e) => await Run();
		Application.Run(form);
	}

	static async Task Run() {
		string home = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "BoF4Recomp");
		string source = Path.Combine(home, "source");
		string zip = Path.Combine(home, "source.zip");
		try {
			Directory.CreateDirectory(home);
			ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
			using (var wc = new WebClient()) {
				wc.Headers.Add("User-Agent", "BoF4-Installer");
				wc.DownloadProgressChanged += (s, e) => {
					if (e.TotalBytesToReceive > 0) {
						bar.Value = (int)(e.BytesReceived * 100 / e.TotalBytesToReceive);
					} else {
						bar.Style = ProgressBarStyle.Marquee;
					}
				};
				string url = "https://codeload.github.com/" + Repo + "/zip/refs/heads/" + Branch;
				await wc.DownloadFileTaskAsync(new Uri(url), zip);
			}
			status.Text = T("Preparando...", "Preparing...");
			bar.Style = ProgressBarStyle.Marquee;
			await Task.Run(() => Unpack(zip, source));
			File.Delete(zip);
			string script = Path.Combine(source, "tools", "installer", "install.ps1");
			if (!File.Exists(script)) {
				throw new Exception("tools\\installer\\install.ps1 missing from the download.");
			}
			Process.Start(new ProcessStartInfo {
				FileName = "powershell.exe",
				Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"" + script + "\"",
				WorkingDirectory = source,
				UseShellExecute = false,
				CreateNoWindow = true,
			});
			form.Close();
		} catch (Exception ex) {
			bar.Style = ProgressBarStyle.Continuous;
			bar.Value = 0;
			MessageBox.Show(T("Não foi possível baixar o instalador:\n\n", "Could not download the installer:\n\n") + ex.Message,
				"Breath of Fire IV", MessageBoxButtons.OK, MessageBoxIcon.Error);
			form.Close();
		}
	}

	// The archive's files (under its one top folder, repo-branch/) over
	// the source folder, replacing those it has and keeping everything else.
	static void Unpack(string zip, string source) {
		using (var archive = ZipFile.OpenRead(zip)) {
			foreach (var entry in archive.Entries) {
				int cut = entry.FullName.IndexOf('/');
				if (cut < 0) {
					continue;
				}
				string rel = entry.FullName.Substring(cut + 1);
				if (rel.Length == 0) {
					continue;
				}
				string path = Path.Combine(source, rel.Replace('/', Path.DirectorySeparatorChar));
				if (rel.EndsWith("/")) {
					Directory.CreateDirectory(path);
					continue;
				}
				Directory.CreateDirectory(Path.GetDirectoryName(path));
				entry.ExtractToFile(path, true);
			}
		}
	}
}
