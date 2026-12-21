program read_wrfout
! OpenMP version (f90_src_parallel): the columns of calc_prw run in parallel.
! Compile with the OpenMP flag (ifort -qopenmp, gfortran -fopenmp) and set OMP_NUM_THREADS;
! without the flag the directives are comments and it is the serial program of f90_src.
!
! Use external modules for variables and shared subroutines
use datvar_s
use shared_io_subs
use netcdf
!implicit none


! --- Read configuration using shared_io_subs subroutine

call init_cordex_environment

! --- Read Grid Information (Latitude, Longitude) ---

call read_geog

! --- Initialising grid and time counters
nzt = nz + 1
nhours = 24

! Determine starting hour offset
ish = 0
if (yeari /= iniyear) then
    nyr = yeari - iniyear
    loop_year = iniyear
    do iyl = 1, nyr, 1
        if ((mod(loop_year, 4) == 0 .and. mod(loop_year, 100) /= 0) .or. mod(loop_year, 400) == 0) then
            yhours = 366 * nhours
        else
            yhours = 365 * nhours
        endif
        ish = ish + yhours
        loop_year = loop_year + 1
    enddo
endif

! Initial padding for start dates
amonthi = pad_int(imonth, 2)
adayi = pad_int(iday, 2)
ahouri = pad_int(ihour, 2)
if (ihour > 0) ish = ish + ihour - 1

! --- Main Processing Loops ---
allocate(outvar(nlon, nlat))
allocate(p(nlon, nlat, nz), pb(nlon, nlat, nz), press(nlon, nlat, nz))
allocate(p_iface(nlon, nlat, nzt))
allocate(qc(nlon, nlat, nz), qi(nlon, nlat, nz), qr(nlon, nlat, nz), qs(nlon, nlat, nz))
allocate(wrfv3D(nlon, nlat, nz))
allocate(psf(nlon, nlat))

it = 0
do year = yeari, yearf,1

  write(ayear, '(i4)') year
  issh = 0

  ! Compute time length and allocate time sensitive variables
  if ((mod(year, 4) == 0 .and. mod(year, 100) /= 0) .or. mod(year, 400) == 0) then
      days = days2
      mydays = 366
  else
      days = days1
      mydays = 365
  endif
  ntime = mydays * nhours

  if (ihour > 0) then
    nhours=nhours-ihour+1
    ntime = ntime - ihour + 1
  endif

  allocate(ttime(ntime))
  allocate(bdtime(2, ntime))
  allocate(outvar_h(nlon, nlat, ntime))

  ! Loop over months
  do month = imonth, nmonths,1

    ndays = days(month)
    amonth = pad_int(month, 2)

    ! Loop over days
    do day = iday, ndays
      aday = pad_int(day, 2)

      ! Loop over hours
      loop_h: do hour = ihour, nhours-1,1

        ahour = pad_int(hour, 2)

        filename = trim(dir_in)//trim(wrfile)//'_d0'//trim(dom)//'_'//ayear//'-'//amonth//'-'//aday//'_'//ahour//'_00_00'
        infile = trim(filename)

        status = nf90_open(infile, nf90_nowrite, ncid)
        call ncerror(status,'opening '//trim(infile))

        ! Read Pressure and Target Variable

        status = nf90_inq_varid(ncid, 'P', varid)
        call ncerror(status,'getting var id P in '//trim(infile))

        status = nf90_get_var(ncid, varid, p, (/xoffset, yoffset, 1/), (/nlon, nlat, nz/))
        call ncerror(status,'reading P from '//trim(infile))

        status = nf90_inq_varid(ncid, 'PB', varid)
        call ncerror(status,'getting var id PB in '//trim(infile))

        status = nf90_get_var(ncid, varid, pb, (/xoffset, yoffset, 1/), (/nlon, nlat, nz/))
        call ncerror(status,'reading PB from '//trim(infile))
!
        press=p+pb
!
        status=nf90_inq_varid(ncid,'PSFC',varid)
        call ncerror(status,'getting var id PSFC in '//trim(infile))

        status=nf90_get_var(ncid,varid,psf,(/xoffset,yoffset/),(/nlon,nlat/),(/1,1/))
        call ncerror(status,'reading PSFC from '//trim(infile))
!
        status=nf90_inq_varid(ncid,wrfvar,varid)
        call ncerror(status,'getting var id '//trim(wrfvar)//' in '//trim(infile))
!
        status=nf90_get_var(ncid,varid,qc,(/xoffset,yoffset,1/),(/nlon,nlat,nz/),(/1,1/))
        call ncerror(status,'reading '//trim(wrfvar)//' from '//trim(infile))
!
        status=nf90_inq_varid(ncid,'QICE',varid)
        call ncerror(status,'getting var id QICE in '//trim(infile))
!
        status=nf90_get_var(ncid,varid,qi,(/xoffset,yoffset,1/),(/nlon,nlat,nz/),(/1,1/))
        call ncerror(status,'reading QICE from '//trim(infile))
!
        status=nf90_inq_varid(ncid,'QRAIN',varid)
        call ncerror(status,'getting var id QRAIN in '//trim(infile))
!
        status=nf90_get_var(ncid,varid,qr,(/xoffset,yoffset,1/),(/nlon,nlat,nz/),(/1,1/))
        call ncerror(status,'reading QRAIN from '//trim(infile))
!
        status=nf90_inq_varid(ncid,'QSNOW',varid)
        call ncerror(status,'getting var id QSNOW in '//trim(infile))
!
        status=nf90_get_var(ncid,varid,qs,(/xoffset,yoffset,1/),(/nlon,nlat,nz/),(/1,1/))
        call ncerror(status,'reading QSNOW from '//trim(infile))
!
        status = nf90_close(ncid)
        call ncerror(status,'closing '//trim(infile))
!
! Compute atmosphere water content
!
        wrfv3D=qc+qi+qr+qs
!
        call calc_prw
!
        ish = ish + 1
        issh = issh + 1
        ttime(issh) = float(ish) - 1
        bdtime(1, issh) = ish - 1
        bdtime(2, issh) = ish

        outvar_h(:, :, issh) = outvar(:, :)

      enddo loop_h    ! end hour
!
      ihour=0
      nhours=24
!
    enddo             ! end day
    iday = 1
  enddo               ! end month

  ! Write annual output using shared subroutine
  write(ayearf, '(i4)') year
  write(ayeari, '(i4)') year

  call write_output

  imonth = 1
enddo

contains
!
!----------------------------------------------------------------------------------------------------
!
subroutine calc_prw
use datvar_s        
real :: pwd_s
!
p_iface(:,:,1)    = psf(:,:)
p_iface(:,:,nz+1) = p_top

!$omp parallel do private(iy, k, pwd_s) schedule(static)
do ix=1,nlon
  do iy=1,nlat
!
     pwd_s=0.
!
     do k=1,nz
       if(k < nz) p_iface(ix,iy,k+1) = 0.5 * (press(ix,iy,k) + press(ix,iy,k+1))

       pwd_s=pwd_s+(wrfv3D(ix,iy,k)/(wrfv3D(ix,iy,k)+1))*(p_iface(ix,iy,k)-p_iface(ix,iy,k+1))
     enddo
     outvar(ix,iy)=pwd_s/g
!
  enddo
enddo
!$omp end parallel do
!
end subroutine calc_prw
!
!-------------------------------------------------------------------------------------------------
!
subroutine write_output
! Logic to prepare filenames and call NetCDF writer
use datvar_s
use shared_io_subs
use netcdf

amonthf = pad_int(month-1, 2)
adayf = pad_int(day-1, 2)
ahourf = pad_int(hour-1, 2)

freq='1hr'
frequency=trim(adjustl(freq))

! Create output filename based on metadata
outfile=trim(dir_out)//trim(vaid)//trim(outdom)//trim(freq)//'_'//trim(time_label(ttime(1),ttime(ntime)))//'.nc'
fnameout=trim(adjustl(outfile))

if (factor /= 0.) outvar_h = outvar_h * factor

call date_and_time(date,times,zone,values)
!
!Values    1    2    3      4       5     6      7       8
!Meaning Year Month Day Time_zone  Hour Minute Second  Millisecond
!                       offset(min)
!
write(yyyy,'(i4)')values(1)
mm = pad_int(values(2), 2)
dd = pad_int(values(3), 2)
hh = pad_int(values(5), 2)
mn = pad_int(values(6), 2)
ss = pad_int(values(7), 2)

cdate=yyyy//'-'//mm//'-'//dd//'-T'//hh//':'//mn//':'//ss//'Z'
creationdate=cdate(1:len_trim(cdate))
!
! Call the shared NetCDF writer from shared_io_subs
!
call write_netcdf_rtime_3d(outvar_h, ntime, ttime, bdtime)

deallocate(ttime)
deallocate(bdtime)
deallocate(outvar_h)

end subroutine write_output


end program read_wrfout
