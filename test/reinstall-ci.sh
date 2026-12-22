#!/bin/bash
set -euo pipefail
db=$1
if [[ $db = postgres ]]; then
  sudo -u postgres psql -c "CREATE ROLE eo_rpm LOGIN PASSWORD 'testonly'"
  sudo -u postgres createdb -O eo_rpm eo_rpm
  client=(env PGPASSWORD=testonly psql -h127.0.0.1 -Ueo_rpm -At -v ON_ERROR_STOP=1)
  schema=postgresql
else
  mysql -uroot -proot -e "CREATE DATABASE eo_rpm; CREATE USER 'eo_rpm'@'localhost' IDENTIFIED BY 'testonly'; GRANT ALL ON eo_rpm.* TO 'eo_rpm'@'localhost'"
  client=(mysql -h127.0.0.1 -ueo_rpm -ptestonly -N eo_rpm)
  schema=mysql
fi
"${client[@]}" < "server/schema/$schema/createdb.sql"
echo '{"services":{"CoAuthoring":{"sql":{"type":"'$db'","dbHost":"127.0.0.1","dbName":"eo_rpm","dbUser":"eo_rpm","dbPass":"testonly"}}}}' > local.json
cat > npm/json <<'EOF'
#!/bin/bash
jq -r ".$3 // empty" "$2"
EOF
chmod +x npm/json
build() {
  cat > probe.spec <<EOF
Name: eo-reinstall-probe
Version: $1
Release: $2
Summary: RPM scriptlet test
License: AGPL-3.0-only
BuildArch: noarch
%global _package_name %{name}
%global _product_version %{version}
%global _build_number %{release}
%description
Disposable package
%install
mkdir -p %{buildroot}/usr/share/eo-reinstall-probe
touch %{buildroot}/usr/share/eo-reinstall-probe/marker
%post -p /bin/bash
echo "post argument=\$1"
rpm -q --qf '%%{VERSION}-%%{RELEASE}\n' %{name}
DIR=$PWD
LOCAL_CONFIG=$PWD/local.json
JSON="$PWD/npm/json -f $PWD/local.json"
EOF
  sed -n '/^IS_UPGRADE=/,/^esac$/p' "$spec" >>probe.spec
  echo 'if [ "$IS_UPGRADE" = true ]; then' >>probe.spec
  sed -n '/^  if ! rpm -q /,/^  fi$/p' "$spec" >>probe.spec
  echo 'fi' >>probe.spec
  echo '%files' >>probe.spec
  echo '/usr/share/eo-reinstall-probe/marker' >>probe.spec
  grep -q removetbl.sql probe.spec
  rpmbuild -bb --quiet --define "_topdir $PWD/build" probe.spec
}
spec=rpm/common.spec
build 1 1
build 1 2
build 2 2
pkg=build/RPMS/noarch/eo-reinstall-probe-1-1.noarch.rpm
sudo rpm -i --nodeps "$pkg"
seed() { echo "INSERT INTO doc_changes VALUES ('t','doc',1,'u','u','user','saved',CURRENT_TIMESTAMP)" | "${client[@]}"; }
seed
count() { echo 'SELECT COUNT(*) FROM doc_changes' | "${client[@]}"; }
test "$(count)" = 1
sudo rpm --reinstall --nodeps "$pkg"
echo "Rows after reinstall: $(count)"
test "$(count)" = 1
sudo rpm -U --replacepkgs --nodeps "$pkg"
test "$(count)" = 1
for next in 1-2 2-2; do
  sudo rpm -U --nodeps "build/RPMS/noarch/eo-reinstall-probe-$next.noarch.rpm"
  echo "Rows after upgrade to $next: $(count)"
  test "$(count)" = 0
  seed
done
sudo rpm -U --oldpackage --nodeps "$pkg"
echo "Rows after downgrade: $(count)"
test "$(count)" = 0
